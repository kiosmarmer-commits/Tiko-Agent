import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

import 'ssrf.dart';

/// Firecrawl any-doc tool (plugin Hermes-parity): scrape dokumen jadi
/// markdown lewat Firecrawl API.
///
/// POST `{baseUrl}/v1/scrape` dengan body `{url, formats: ['markdown']}` dan
/// Bearer key dari param [apiKey] atau env `FIRECRAWL_API_KEY`; hasil yang
/// diekstrak adalah `data.markdown`. Fail-closed: tanpa key atau HTTP >= 400
/// dikembalikan sebagai error. Base URL diverifikasi [SsrfGuard].
class FirecrawlAnyDocTool implements Tool {
  FirecrawlAnyDocTool({
    String? apiKey,
    this.baseUrl = 'https://api.firecrawl.dev',
    this.httpClient,
    this.timeout = const Duration(seconds: 60),
    SsrfGuard? ssrf,
  })  : apiKey = apiKey ?? Platform.environment['FIRECRAWL_API_KEY'],
        _ssrf = ssrf ?? SsrfGuard();

  final String? apiKey;
  final String baseUrl;
  final http.Client? httpClient;
  final Duration timeout;
  final SsrfGuard _ssrf;

  String get name => 'firecrawl_anydoc';

  String get description =>
      'Scrape a web page or document (PDF, DOCX, HTML) into Markdown via '
      'the Firecrawl API. Requires FIRECRAWL_API_KEY.';

  @override
  ToolSpec get spec => ToolSpec(
        name: name,
        description: description,
        inputSchema: {
          'type': 'object',
          'properties': {
            'url': {
              'type': 'string',
              'description': 'URL dokumen yang akan di-scrape',
            },
            'only_main_content': {
              'type': 'boolean',
              'description': 'Hanya konten utama (default true)',
            },
          },
          'required': ['url'],
        },
        risk: 'medium',
        timeoutSec: 90,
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
          'Firecrawl: API key tidak ada. Set FIRECRAWL_API_KEY (fail-closed).');
    }
    final url = args['url'] as String?;
    if (url == null || url.trim().isEmpty) return _err('url is required');

    final baseCheck = await _ssrf.checkUrl(baseUrl);
    if (baseCheck != null) {
      return _err('Firecrawl base URL ditolak: $baseCheck');
    }

    final client = httpClient ?? http.Client();
    try {
      final res = await client
          .post(
            Uri.parse('$baseUrl/v1/scrape'),
            headers: {
              'Authorization': 'Bearer $key',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'url': url,
              'formats': ['markdown'],
              'only_main_content': args['only_main_content'] is bool
                  ? args['only_main_content']
                  : true,
            }),
          )
          .timeout(timeout);
      if (res.statusCode == 401 || res.statusCode == 403) {
        return _err(
            'Firecrawl auth ditolak (HTTP ${res.statusCode}) - periksa API key');
      }
      if (res.statusCode >= 400) {
        return _err('Firecrawl HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final data = json['data'] as Map<String, dynamic>? ?? {};
      final markdown = data['markdown'] as String? ?? '';
      if (markdown.isEmpty) {
        return _err('Firecrawl tidak mengembalikan markdown');
      }
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'url': json['url'] as String? ?? url,
          'markdown': markdown,
          'metadata': data['metadata'],
        }),
        isError: false,
      );
    } catch (e) {
      return _err('Firecrawl error: $e');
    } finally {
      if (httpClient == null) client.close();
    }
  }
}
