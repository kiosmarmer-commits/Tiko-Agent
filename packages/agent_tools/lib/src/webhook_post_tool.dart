import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'egress.dart';
import 'ssrf.dart';

/// `webhook_post` — kirim payload JSON ke webhook layanan lain (outbound).
/// Fitur keamanan (mengikuti pola `http_request`):
/// - SSRF guard + pinned HTTP client (IP privat diblokir, redirect di-recheck);
/// - signature HMAC-SHA256 opsional atas raw body dengan secret dari env
///   ([secretEnv] berisi NAMA variabel, bukan nilainya — secret hanya dari
///   environment, sesuai konvensi `TIKO_*`);
/// - retry terbatas dengan backoff untuk error transport / 5xx;
/// - header `X-Tiko-Delivery` idempotency key unik per call.
class WebhookPostTool implements Tool {
  WebhookPostTool({
    Map<String, String>? env,
    SsrfGuard? ssrf,
    http.Client? client,
    this.maxRetries = 3,
  })  : _env = env,
        _ssrf = ssrf ?? SsrfGuard(),
        _client = client;

  /// Env supplier (injeksi untuk test); null = Platform.environment.
  final Map<String, String>? _env;
  final SsrfGuard _ssrf;
  final http.Client? _client;
  final int maxRetries;

  Map<String, String> get _effectiveEnv => _env ?? Platform.environment;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'webhook_post',
        description:
            'POST JSON ke webhook eksternal. HMAC-SHA256 opsional via '
            'secret_env (NAMA variabel env berisi secret). Retry terbatas; '
            'IP privat diblokir (SSRF).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'url': {'type': 'string', 'description': 'URL webhook (https).'},
            'payload': {
              'type': 'object',
              'description': 'Objek JSON yang dikirim sebagai body.',
            },
            'headers': {
              'type': 'object',
              'additionalProperties': {'type': 'string'},
              'description': 'Header tambahan (opsional).',
            },
            'secret_env': {
              'type': 'string',
              'description':
                  'Nama variabel env yang berisi secret HMAC (opsional). '
                  'Signature dikirim sebagai header X-Tiko-Signature: sha256=<hex>. '
                  'Jangan kirim nilai secret di sini.',
            },
            'retries': {
              'type': 'integer',
              'description': 'Maks percobaan ulang (0-3, default 2).',
            },
            'timeout_sec': {
              'type': 'integer',
              'description': 'Timeout per percobaan 5-30 detik (default 15).',
            },
          },
          'required': ['url', 'payload'],
        },
        risk: 'high',
        timeoutSec: 120,
        maxOutputChars: 20000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final url = ((args['url'] as String?) ?? '').trim();
    if (url.isEmpty) {
      return const ToolResult(
          callId: '', content: 'error: url wajib', isError: true);
    }
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      return const ToolResult(
          callId: '', content: 'error: URL invalid (http/https)', isError: true);
    }
    final payloadRaw = args['payload'];
    if (payloadRaw is! Map) {
      return const ToolResult(
          callId: '', content: 'error: payload harus objek JSON', isError: true);
    }
    final body = jsonEncode(payloadRaw);

    final egressErr = egressCheck(this, ctx, url);
    if (egressErr != null) {
      return ToolResult(callId: '', content: 'error: $egressErr', isError: true);
    }
    final ssrfErr = await _ssrf.checkUrl(url);
    if (ssrfErr != null) {
      return ToolResult(
          callId: '', content: 'SSRF blocked: $ssrfErr', isError: true);
    }

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': 'tiko-agent/0.1',
      'X-Tiko-Delivery':
          'wh-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
    };
    final rawHeaders = args['headers'];
    if (rawHeaders is Map) {
      for (final e in rawHeaders.entries) {
        headers[e.key.toString()] = e.value.toString();
      }
    }
    final secretEnvName = ((args['secret_env'] as String?) ?? '').trim();
    if (secretEnvName.isNotEmpty) {
      final secret = _effectiveEnv[secretEnvName];
      if (secret == null || secret.isEmpty) {
        return ToolResult(
          callId: '',
          content: "error: secret env '$secretEnvName' tidak tersedia "
              '(fail-closed; set variabel env lalu ulangi)',
          isError: true,
        );
      }
      final digest = crypto.Hmac(crypto.sha256, utf8.encode(secret))
          .convert(utf8.encode(body))
          .toString();
      headers['X-Tiko-Signature'] = 'sha256=$digest';
    }

    var retries = (args['retries'] as num?)?.toInt() ?? 2;
    if (retries < 0) retries = 0;
    if (retries > maxRetries - 1) retries = maxRetries - 1;
    final retryPolicy = RetryPolicy(
      maxRetries: retries,
      baseDelay: const Duration(milliseconds: 500),
      maxDelay: const Duration(seconds: 2),
    );
    final timeoutSec = ((args['timeout_sec'] as num?)?.toInt() ?? 15)
        .clamp(5, 30);

    final client = _client ?? IOClient(_ssrf.pinnedHttpClient());
    http.Response? lastResponse;
    Object? lastError;
    try {
      for (var attempt = 0; attempt <= retries; attempt++) {
        if (attempt > 0) {
          await Future<void>.delayed(retryPolicy.delayFor(attempt));
        }
        try {
          final res = await client
              .post(uri, headers: headers, body: body)
              .timeout(Duration(seconds: timeoutSec));
          lastResponse = res;
          if (res.statusCode < 500) break;
        } on TimeoutException catch (e) {
          lastError = e;
        } on http.ClientException catch (e) {
          lastError = e;
        }
      }
    } finally {
      if (_client == null) client.close();
    }

    if (lastResponse != null) {
      final ok = lastResponse.statusCode >= 200 && lastResponse.statusCode < 300;
      var preview = lastResponse.body;
      if (preview.length > 4000) preview = '${preview.substring(0, 4000)}…';
      return ToolResult(
        callId: '',
        content: 'HTTP ${lastResponse.statusCode}\n$preview',
        isError: !ok,
      );
    }
    return ToolResult(
      callId: '',
      content:
          'error: semua $maxRetries percobaan gagal (transport/timeout): $lastError',
      isError: true,
    );
  }
}
