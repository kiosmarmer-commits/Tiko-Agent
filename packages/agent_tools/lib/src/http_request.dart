import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'egress.dart';
import 'ssrf.dart';
import 'text_decoding.dart';

/// http_request — high risk, domain allowlist + SSRF (AGD-03).
class HttpRequestTool implements Tool {
  HttpRequestTool({
    this.domainAllowlist = const [],
    SsrfGuard? ssrf,
    http.Client? client,
  }) : _ssrf = ssrf ?? SsrfGuard(),
       _client = client;

  final List<String> domainAllowlist;
  final SsrfGuard _ssrf;
  final http.Client? _client;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'http_request',
    description:
        'HTTP request ke domain yang diizinkan. method GET/POST/PUT/DELETE. Body opsional.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'method': {'type': 'string'},
        'url': {'type': 'string'},
        'headers': {'type': 'object'},
        'body': {'type': 'string'},
      },
      'required': ['url'],
    },
    risk: 'high',
    timeoutSec: 30,
    maxOutputChars: 50000,
  );

  // Header yang terikat ke origin; dibuang saat redirect lintas origin.
  static const _sensitiveHeaders = {
    'authorization',
    'cookie',
    'proxy-authorization',
    'x-api-key',
    'x-auth-token',
    'api-key',
  };

  static bool _sameOrigin(Uri a, Uri b) =>
      a.scheme == b.scheme &&
      a.host.toLowerCase() == b.host.toLowerCase() &&
      a.port == b.port;

  /// Baca body dengan batas byte; null bila melebihi `maxBytes`.
  Future<http.Response?> _readBounded(http.StreamedResponse streamed) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in streamed.stream) {
      if (builder.length + chunk.length > _ssrf.maxBytes) return null;
      builder.add(chunk);
    }
    return http.Response.bytes(
      builder.takeBytes(),
      streamed.statusCode,
      headers: streamed.headers,
      request: streamed.request,
      isRedirect: streamed.isRedirect,
      persistentConnection: streamed.persistentConnection,
      reasonPhrase: streamed.reasonPhrase,
    );
  }

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final url = (args['url'] as String?)?.trim() ?? '';
    if (url.isEmpty) {
      return const ToolResult(callId: '', content: 'url wajib', isError: true);
    }
    final method = ((args['method'] as String?) ?? 'GET').toUpperCase();
    final egressErr = egressCheck(this, ctx, url);
    if (egressErr != null) {
      return ToolResult(callId: '', content: egressErr, isError: true);
    }
    final ssrfErr = await _ssrf.checkUrl(url);
    if (ssrfErr != null) {
      return ToolResult(
        callId: '',
        content: 'SSRF blocked: $ssrfErr',
        isError: true,
      );
    }
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return const ToolResult(
        callId: '',
        content: 'URL invalid',
        isError: true,
      );
    }
    if (domainAllowlist.isNotEmpty) {
      final host = uri.host.toLowerCase();
      final ok = domainAllowlist.any((d) {
        final dd = d.toLowerCase();
        return host == dd || host.endsWith('.$dd');
      });
      if (!ok) {
        return ToolResult(
          callId: '',
          content: 'Domain tidak di allowlist: $host',
          isError: true,
        );
      }
    }

    final headers = <String, String>{'User-Agent': 'agent_dart/0.1'};
    final rawHeaders = args['headers'];
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        headers['$k'] = '$v';
      });
    }
    final body = args['body'] as String?;
    final client = _client ?? IOClient(_ssrf.pinnedHttpClient());
    try {
      // Redirect ditangani manual agar tiap hop divalidasi ulang
      // (SSRF + allowlist); client auto-redirect hanya memvalidasi URL awal.
      var current = uri;
      var currentMethod = method;
      var currentBody = body;
      http.Response? res;
      for (var hop = 0; hop <= _ssrf.maxRedirects; hop++) {
        final blockHop = await _ssrf.checkUrl(current.toString());
        if (blockHop != null) {
          return ToolResult(
            callId: '',
            content: 'SSRF blocked${hop > 0 ? ' on redirect' : ''}: $blockHop',
            isError: true,
          );
        }
        if (domainAllowlist.isNotEmpty) {
          final host = current.host.toLowerCase();
          final ok = domainAllowlist.any((d) {
            final dd = d.toLowerCase();
            return host == dd || host.endsWith('.$dd');
          });
          if (!ok) {
            return ToolResult(
              callId: '',
              content:
                  'Domain tidak di allowlist${hop > 0 ? ' (redirect)' : ''}: $host',
              isError: true,
            );
          }
        }
        final req = http.Request(currentMethod, current)
          ..followRedirects = false
          ..maxRedirects = 0
          ..headers.addAll(headers);
        if (currentBody != null &&
            (currentMethod == 'POST' ||
                currentMethod == 'PUT' ||
                currentMethod == 'PATCH')) {
          req.body = currentBody;
        }
        final streamed =
            await client.send(req).timeout(const Duration(seconds: 25));
        res = await _readBounded(streamed)
            .timeout(const Duration(seconds: 25));
        if (res == null) {
          return ToolResult(
            callId: '',
            content:
                'http_request error: response terlalu besar (maks ${_ssrf.maxBytes} byte)',
            isError: true,
          );
        }
        if (res.statusCode >= 300 && res.statusCode < 400) {
          final loc = res.headers['location'];
          if (loc == null || loc.isEmpty) break;
          final next = current.resolve(loc);
          if (next.scheme != 'http' && next.scheme != 'https') {
            return ToolResult(
              callId: '',
              content:
                  'Redirect ke skema tidak diizinkan: ${next.scheme}',
              isError: true,
            );
          }
          if (res.statusCode == 301 ||
              res.statusCode == 302 ||
              res.statusCode == 303) {
            currentMethod = 'GET';
            currentBody = null;
            headers.remove('content-length');
          }
          if (!_sameOrigin(current, next)) {
            headers.removeWhere(
              (k, _) => _sensitiveHeaders.contains(k.toLowerCase()),
            );
          }
          current = next;
          continue;
        }
        break;
      }
      final response = res;
      if (response == null) {
        return const ToolResult(
          callId: '',
          content: 'http_request error: tidak ada respons',
          isError: true,
        );
      }
      if (response.statusCode >= 300 && response.statusCode < 400) {
        return ToolResult(
          callId: '',
          content:
              'http_request error: terlalu banyak redirect (maks ${_ssrf.maxRedirects})',
          isError: true,
        );
      }
      var content = decodeHttpResponse(response);
      if (content.length > 40000) content = '${content.substring(0, 40000)}…';
      // Taint is applied by host when wrapping; mark clearly
      return ToolResult(
        callId: '',
        content:
            '<untrusted_data source="http_request">\nHTTP ${response.statusCode}\n$content\n</untrusted_data>',
      );
    } catch (e) {
      return ToolResult(
        callId: '',
        content: 'http_request error: $e',
        isError: true,
      );
    } finally {
      if (_client == null) client.close();
    }
  }
}
