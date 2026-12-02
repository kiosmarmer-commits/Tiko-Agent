import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

import 'ssrf.dart';

/// Nous Portal cloud browser tool (plugin Hermes-parity).
///
/// Mengambil konten halaman lewat browser cloud Nous Research (Tool
/// Gateway): POST `{baseUrl}/v1/browser/sessions` dengan body `{url}` dan
/// respons `{content, url, status}`. Kredensial: Bearer token dari param
/// [apiKey] atau env `NOUS_PORTAL_API_KEY` — fail-closed bila tidak ada.
/// Base URL diverifikasi dengan [SsrfGuard] sebelum dipakai.
class NousPortalBrowserTool implements Tool {
  NousPortalBrowserTool({
    String? apiKey,
    this.baseUrl = 'https://api.nousresearch.com',
    this.httpClient,
    this.timeout = const Duration(seconds: 30),
    SsrfGuard? ssrf,
  })  : apiKey = apiKey ?? Platform.environment['NOUS_PORTAL_API_KEY'],
        _ssrf = ssrf ?? SsrfGuard();

  final String? apiKey;
  final String baseUrl;
  final http.Client? httpClient;
  final Duration timeout;
  final SsrfGuard _ssrf;

  String get name => 'nous_portal_browser';

  String get description =>
      'Cloud browser via Nous Portal Tool Gateway: fetch rendered page '
      'content without a local browser. Requires NOUS_PORTAL_API_KEY.';

  @override
  ToolSpec get spec => ToolSpec(
        name: name,
        description: description,
        inputSchema: {
          'type': 'object',
          'properties': {
            'url': {
              'type': 'string',
              'description': 'URL halaman yang akan dirender',
            },
            'wait_ms': {
              'type': 'integer',
              'description': 'Waktu tunggu render (opsional)',
            },
          },
          'required': ['url'],
        },
        risk: 'medium',
        timeoutSec: 60,
      );

  ToolResult _err(String message) => ToolResult(
        callId: '',
        content: jsonEncode({'error': message}),
        isError: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final key = (apiKey ?? '').trim();
    if (key.isEmpty) {
      return _err(
          'Nous Portal: API key tidak ada. Set NOUS_PORTAL_API_KEY (fail-closed).');
    }
    final url = args['url'] as String?;
    if (url == null || url.trim().isEmpty) return _err('url is required');

    final baseCheck = await _ssrf.checkUrl(baseUrl);
    if (baseCheck != null) {
      return _err('Nous Portal base URL ditolak: $baseCheck');
    }

    final client = httpClient ?? http.Client();
    try {
      final uri = Uri.parse('$baseUrl/v1/browser/sessions');
      final res = await client
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer $key',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'url': url,
              if (args['wait_ms'] is int) 'wait_ms': args['wait_ms'],
            }),
          )
          .timeout(timeout);
      if (res.statusCode == 401 || res.statusCode == 403) {
        return _err(
            'Nous Portal auth ditolak (HTTP ${res.statusCode}) - periksa API key');
      }
      if (res.statusCode >= 400) {
        return _err('Nous Portal HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final content = json['content'] as String? ?? '';
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'url': json['url'] as String? ?? url,
          'status': json['status'],
          'content': content,
        }),
        isError: false,
      );
    } catch (e) {
      return _err('Nous Portal error: $e');
    } finally {
      if (httpClient == null) client.close();
    }
  }
}
