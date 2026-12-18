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

(http.Client, List<http.BaseRequest>) _recordingClient(
  Future<http.Response> Function(http.BaseRequest) handler,
) {
  final requests = <http.BaseRequest>[];
  final client = MockClient((request) async {
    requests.add(request);
    return handler(request);
  });
  return (client, requests);
}

Future<ToolResult> _run(
  WebSearchTool tool, {
  Map<String, dynamic> args = const {'query': 'tes'},
}) async {
  final session = Session(id: 's', channel: 'cli', userKey: 'u');
  return tool.run(args, ToolContext(session: session, workspacePath: '.'));
}

http.Response _searxHits(List<Map<String, String>> hits) =>
    http.Response(jsonEncode({'results': hits}), 200);

void main() {
  test('Parallel error transport → fallback ke provider berikutnya', () async {
    final (client, requests) = _recordingClient((request) async {
      if (request.url.host == '127.0.0.1') return _searxHits(const []);
      if (request.url.host == 'api.parallel.ai') {
        throw Exception('koneksi putus');
      }
      return http.Response(
        jsonEncode({
          'RelatedTopics': [
            {'FirstURL': 'https://ddg.example/1', 'Text': 'Hasil DDG'},
          ],
        }),
        200,
      );
    });
    final tool = WebSearchTool(
      searxngBaseUrl: 'http://127.0.0.1:1',
      ddgsEnabled: true,
      ddgHtmlEnabled: false,
      parallelApiKey: 'p-key',
      providerOrder: const ['searxng', 'parallel', 'ddgs'],
      client: client,
      ssrf: _NoopSsrf(),
    );

    final res = await _run(tool);

    expect(res.isError, isFalse);
    expect(res.content, contains('https://ddg.example/1'));
    expect(
      requests.where((r) => r.url.host == 'api.parallel.ai'),
      isNotEmpty,
    );
    expect(
      requests.where((r) => r.url.host == 'api.duckduckgo.com'),
      isNotEmpty,
    );
  });

  test('Tavily error transport → fallback ke provider berikutnya', () async {
    final (client, requests) = _recordingClient((request) async {
      if (request.url.host == '127.0.0.1') return _searxHits(const []);
      if (request.url.host == 'api.tavily.com') {
        throw Exception('timeout koneksi');
      }
      return http.Response(
        jsonEncode({
          'RelatedTopics': [
            {'FirstURL': 'https://ddg.example/2', 'Text': 'Hasil DDG'},
          ],
        }),
        200,
      );
    });
    final tool = WebSearchTool(
      searxngBaseUrl: 'http://127.0.0.1:1',
      ddgsEnabled: true,
      ddgHtmlEnabled: false,
      tavilyApiKey: 'tvly-k',
      providerOrder: const ['searxng', 'tavily', 'ddgs'],
      client: client,
      ssrf: _NoopSsrf(),
    );

    final res = await _run(tool);

    expect(res.isError, isFalse);
    expect(res.content, contains('https://ddg.example/2'));
    expect(
      requests.where((r) => r.url.host == 'api.tavily.com'),
      isNotEmpty,
    );
    expect(
      requests.where((r) => r.url.host == 'api.duckduckgo.com'),
      isNotEmpty,
    );
  });

  test('Pesan "Semua provider gagal" memakai newline nyata', () async {
    final (client, _) = _recordingClient((request) async {
      throw Exception('SearXNG down');
    });
    final tool = WebSearchTool(
      searxngBaseUrl: 'http://127.0.0.1:1',
      ddgsEnabled: false,
      ddgHtmlEnabled: false,
      client: client,
      ssrf: _NoopSsrf(),
    );

    final res = await _run(tool);

    expect(res.isError, isTrue);
    expect(res.content, contains('Semua provider gagal:'));
    expect(res.content, contains('\n[searxng]'));
    expect(res.content.contains(RegExp(r'\\n')), isFalse);
  });

  test('Fetch halaman: redirect ditangani manual per-hop', () async {
    final (client, requests) = _recordingClient((request) async {
      if (request.url.host == '127.0.0.1') {
        return _searxHits(const [
          {
            'title': 'Halaman A',
            'url': 'https://fetch-a.example/page',
            'content': 'cuplikan',
          },
        ]);
      }
      if (request.url.path == '/page') {
        return http.Response('', 302, headers: {
          'location': 'https://fetch-a.example/final',
        });
      }
      if (request.url.path == '/final') {
        return http.Response(
          '<html><body>isi halaman final</body></html>',
          200,
        );
      }
      return http.Response('not found', 404);
    });
    final tool = WebSearchTool(
      searxngBaseUrl: 'http://127.0.0.1:1',
      ddgsEnabled: false,
      ddgHtmlEnabled: false,
      client: client,
      ssrf: _NoopSsrf(),
    );

    final res = await _run(tool);

    expect(res.isError, isFalse);
    expect(res.content, contains('isi halaman final'));
    final pageReqs =
        requests.where((r) => r.url.host == 'fetch-a.example').toList();
    expect(pageReqs, hasLength(2));
    expect(pageReqs.first.followRedirects, isFalse);
  });

  test('Fetch halaman: redirect ke skema non-HTTP diblokir', () async {
    final (client, requests) = _recordingClient((request) async {
      if (request.url.host == '127.0.0.1') {
        return _searxHits(const [
          {
            'title': 'Halaman B',
            'url': 'https://fetch-b.example/page',
            'content': 'cuplikan',
          },
        ]);
      }
      if (request.url.path == '/page') {
        return http.Response('', 302, headers: {
          'location': 'ftp://fetch-b.example/x',
        });
      }
      return http.Response('not found', 404);
    });
    final tool = WebSearchTool(
      searxngBaseUrl: 'http://127.0.0.1:1',
      ddgsEnabled: false,
      ddgHtmlEnabled: false,
      client: client,
      ssrf: _NoopSsrf(),
    );

    final res = await _run(tool);

    expect(res.isError, isFalse);
    expect(res.content, contains('redirect ke skema tidak diizinkan: ftp'));
    expect(
      requests.where((r) => r.url.host == 'fetch-b.example'),
      hasLength(1),
    );
  });
}
