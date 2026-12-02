import 'dart:async';
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' as io;

/// `run_code_remote` — eksekusi kode di sandbox eksternal yang dideklarasikan
/// operator (audit gap #5). Pola yang sama dipakai harness agent modern 2026
/// (OpenAI Agents SDK: sandbox provider E2B/Daytona/Modal/dll.): kode dijalankan
/// di isolasi level VM, bukan proses lokal.
///
/// Konfigurasi (env, fail-closed — tanpa env tool menolak dengan pesan jujur):
/// - `TIKO_REMOTE_SANDBOX_URL` — endpoint HTTPS yang menerima POST JSON
///   `{code, language, timeout_sec}` dan menjawab JSON `{output, error?}`
///   (kompatibel dengan E2B-style proxy sederhana; endpoint milik operator,
///   bukan layanan pihak ketiga yang di-hardcode).
/// - `TIKO_REMOTE_SANDBOX_TOKEN` — bearer token opsional.
///
/// Keamanan: hanya `https`, redirect ditolak (anti-SSRF), body dibatasi
/// 1 MiB, timeout maksimal 120 detik, token hanya dibaca dari env dan tidak
/// pernah ditulis ke log atau hasil.
class RemoteCodeExecutionTool implements Tool {
  RemoteCodeExecutionTool({required this.env, http.Client? client})
    : client = client ?? io.IOClient();

  /// Env proses (biasanya `effectiveEnv` runtime) — sumber satu-satunya
  /// konfigurasi/secret sesuai konvensi repo.
  final Map<String, String> env;
  final http.Client client;

  static const String _urlKey = 'TIKO_REMOTE_SANDBOX_URL';
  static const String _tokenKey = 'TIKO_REMOTE_SANDBOX_TOKEN';
  static const int _maxResponseBytes = 1 << 20;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'run_code_remote',
    description: 'Jalankan kode di sandbox eksternal berisolasi VM yang '
        'dikonfigurasi operator (env TIKO_REMOTE_SANDBOX_URL). Alternatif '
        'aman untuk eksekusi berisiko tinggi; tanpa konfigurasi tool menolak. '
        'Argumen: code, language (mis. python/javascript/bash), timeout_sec.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'code': {'type': 'string', 'description': 'Kode yang dijalankan.'},
        'language': {
          'type': 'string',
          'description': 'Bahasa/label runtime (diteruskan apa adanya ke sandbox).',
        },
        'timeout_sec': {
          'type': 'integer',
          'description': 'Timeout eksekusi 1-120 detik (default 30).',
        },
      },
      'required': ['code'],
    },
    risk: 'high',
    timeoutSec: 130,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final url = (env[_urlKey] ?? '').trim();
    if (url.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'Sandbox eksternal belum dikonfigurasi — set env '
            'TIKO_REMOTE_SANDBOX_URL (dan opsional TIKO_REMOTE_SANDBOX_TOKEN). '
            'Fail-closed: tidak ada fallback eksekusi lokal.',
        isError: true,
      );
    }
    final isHttps = url.startsWith('https://');
    final isLoopbackHttp = url.startsWith('http://') && _isLoopbackHost(url);
    if (!isHttps && !isLoopbackHttp) {
      return ToolResult(
        callId: '',
        content: isLoopbackHttp
            ? 'TIKO_REMOTE_SANDBOX_URL tidak valid'
            : 'TIKO_REMOTE_SANDBOX_URL wajib https '
                '(http hanya untuk host loopback: 127.0.0.1/localhost/[::1])',
        isError: true,
      );
    }

    final code = (args['code'] as String?)?.trim() ?? '';
    if (code.isEmpty) {
      return const ToolResult(callId: '', content: 'code wajib diisi', isError: true);
    }
    if (code.length > 200000) {
      return const ToolResult(
        callId: '',
        content: 'code terlalu panjang (maks 200000 karakter)',
        isError: true,
      );
    }
    final language = (args['language'] as String?)?.trim() ?? 'python';
    final timeoutSec = (args['timeout_sec'] as num?)?.toInt() ?? 30;
    final cappedTimeout = timeoutSec < 1 ? 1 : (timeoutSec > 120 ? 120 : timeoutSec);

    final request = http.Request('POST', Uri.parse(url))
      ..followRedirects = false
      ..maxRedirects = 0
      ..headers['content-type'] = 'application/json'
      ..headers['accept'] = 'application/json'
      ..body = jsonEncode({
        'code': code,
        'language': language,
        'timeout_sec': cappedTimeout,
      });
    final token = (env[_tokenKey] ?? '').trim();
    if (token.isNotEmpty) {
      request.headers['authorization'] = 'Bearer $token';
    }

    http.Response response;
    try {
      response = await http.Response.fromStream(
        await client.send(request).timeout(Duration(seconds: cappedTimeout + 10)),
      );
    } on TimeoutException {
      return ToolResult(
        callId: '',
        content: 'timeout: sandbox tidak merespons dalam ${cappedTimeout + 10}s',
        isError: true,
      );
    } catch (e) {
      return ToolResult(callId: '', content: 'request gagal: $e', isError: true);
    }

    if (response.statusCode >= 300 && response.statusCode < 400) {
      return const ToolResult(
        callId: '',
        content: 'redirect ditolak (SSRF): sandbox harus merespons langsung',
        isError: true,
      );
    }
    if (response.bodyBytes.length > _maxResponseBytes) {
      return const ToolResult(
        callId: '',
        content: 'output sandbox melebihi batas ukuran (1 MiB)',
        isError: true,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return ToolResult(
        callId: '',
        content: 'sandbox HTTP ${response.statusCode}: ${_oneLine(response.body)}',
        isError: true,
      );
    }

    String output;
    String? error;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        final map = Map<String, dynamic>.from(decoded);
        output = map['output']?.toString() ?? '';
        error = map['error']?.toString();
        if (output.isEmpty && error == null) {
          output = const JsonEncoder.withIndent('  ').convert(map);
        }
      } else {
        output = response.body;
      }
    } catch (_) {
      output = response.body;
    }

    if (error != null && error.isNotEmpty) {
      return ToolResult(callId: '', content: 'sandbox error: $error', isError: true);
    }
    return ToolResult(callId: '', content: output.isEmpty ? '(tidak ada output)' : output);
  }

  /// Hanya host loopback yang boleh memakai http (pengembangan/test lokal);
  /// host lain wajib https.
  static bool _isLoopbackHost(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    return host == '127.0.0.1' || host == 'localhost' || host == '::1';
  }

  String _oneLine(String s, {int limit = 300}) {
    final one = s.replaceAll('\n', ' ');
    return one.length <= limit ? one : '${one.substring(0, limit - 3)}...';
  }
}
