import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// SsrfGuard yang selalu lolos agar tes tidak melakukan DNS lookup.
class _NoopSsrf extends SsrfGuard {
  @override
  Future<String?> checkUrl(String url) async => null;
}

http.Response _html(String body) => http.Response.bytes(
  utf8.encode(body),
  200,
  headers: {'content-type': 'text/html; charset=utf-8'},
);

const _ddgHtmlBody = '''
<div class="result">
  <h2 class="result__title">
    <a class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com%2Fa&amp;rut=abc">Judul A</a>
  </h2>
  <a class="result__snippet">Cuplikan A</a>
</div>
<div class="result">
  <h2 class="result__title"><a class="result__a" href="https://example.com/b">Judul B</a></h2>
  <a class="result__snippet">Cuplikan B</a>
</div>
<div class="result">
  <div class="result__snippet">tanpa judul — di-skip</div>
</div>
''';

Future<ToolResult> _run(WebSearchTool tool) async {
  final session = Session(id: 's', channel: 'cli', userKey: 'u');
  return tool.run(
    {'query': 'tes', 'fetch_pages': false},
    ToolContext(session: session, workspacePath: '.'),
  );
}

WebSearchTool _tool(http.Client client) => WebSearchTool(
  searxngBaseUrl: 'http://127.0.0.1:8080',
  client: client,
  ssrf: _NoopSsrf(),
);

void main() {
  test('DDG-S1: ddgs kosong → fallback ke ddg_html, URL uddg dibongkar', () async {
    final hosts = <String>[];
    final client = MockClient((request) async {
      hosts.add(request.url.host);
      if (request.url.host == '127.0.0.1') {
        throw Exception('connection refused');
      }
      if (request.url.host == 'api.duckduckgo.com') {
        return http.Response('{"RelatedTopics": []}', 200);
      }
      if (request.url.host == 'html.duckduckgo.com') {
        expect(request.url.queryParameters['q'], 'tes');
        return _html(_ddgHtmlBody);
      }
      return http.Response('not found', 404);
    });
    final res = await _run(_tool(client));
    expect(res.isError, isFalse, reason: res.content);
    expect(hosts, contains('html.duckduckgo.com'));
    expect(res.content, contains('https://example.com/a'));
    expect(res.content, contains('https://example.com/b'));
    expect(res.content, contains('Judul A'));
    expect(res.content, contains('Cuplikan B'));
  });

  test('DDG-S2: ddg_html 5xx → fallback eligible, chain lanjut lalu gagal jujur', () async {
    final client = MockClient((request) async {
      if (request.url.host == '127.0.0.1') {
        throw Exception('connection refused');
      }
      if (request.url.host == 'api.duckduckgo.com') {
        return http.Response('{"RelatedTopics": []}', 200);
      }
      if (request.url.host == 'html.duckduckgo.com') {
        return http.Response('busy', 503);
      }
      return http.Response('not found', 404);
    });
    final res = await _run(_tool(client));
    expect(res.isError, isTrue);
    expect(res.content, contains('ddg_html'));
  });

  test('DDG-S3: semua provider keyless gagal → pesan error gabungan', () async {
    final client = MockClient((request) async {
      if (request.url.host == '127.0.0.1' ||
          request.url.host == 'api.duckduckgo.com' ||
          request.url.host == 'html.duckduckgo.com') {
        throw Exception('connection refused');
      }
      return http.Response('not found', 404);
    });
    final res = await _run(_tool(client));
    expect(res.isError, isTrue);
    expect(res.content, contains('ddgs'));
    expect(res.content, contains('ddg_html'));
    expect(res.content, contains('searxng'));
  });
}
