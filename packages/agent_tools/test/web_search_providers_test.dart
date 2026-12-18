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

(http.Client, List<http.Request>) _recordingClient(
  Future<http.Response> Function(http.Request) handler,
) {
  final requests = <http.Request>[];
  final client = MockClient((request) async {
    requests.add(request);
    return handler(request);
  });
  return (client, requests);
}

Future<ToolResult> _run(WebSearchTool tool) async {
  final session = Session(id: 's', channel: 'cli', userKey: 'u');
  return tool.run({
    'query': 'tes',
    'fetch_pages': false,
  }, ToolContext(session: session, workspacePath: '.'));
}

void main() {
  // SearXNG selalu aktif dan dicoba pertama — mock balas kosong agar chain
  // lanjut ke provider yang sedang dites.
  Future<http.Response> Function(http.Request) searxEmpty(
    Future<http.Response> Function(http.Request) target,
  ) =>
      (request) async => request.url.host == '127.0.0.1'
      ? http.Response(jsonEncode({'results': []}), 200)
      : target(request);

  test(
    'BrightData: memetakan organic results dan mengirim zone + format json',
    () async {
      final (client, requests) = _recordingClient(
        searxEmpty((request) async {
          return http.Response(
            jsonEncode({
              'organic': [
                {
                  'title': 'Hasil BrightData',
                  'url': 'https://bd.example/a',
                  'description': 'cuplikan A',
                },
                {'title': '', 'url': 'https://bd.example/kosong'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final tool = WebSearchTool(
        searxngBaseUrl: 'http://127.0.0.1:1',
        ddgsEnabled: false,
        ddgHtmlEnabled: false,
        brightdataApiKey: 'bd-token',
        brightdataZone: 'serp',
        maxResults: 5,
        client: client,
        ssrf: _NoopSsrf(),
      );

      final res = await _run(tool);

      expect(res.isError, isFalse);
      expect(res.content, contains('Hasil BrightData'));
      expect(res.content, contains('https://bd.example/a'));
      expect(res.content, isNot(contains('bd.example/kosong')));
      final req = requests.firstWhere(
        (r) => r.url.host == 'api.brightdata.com',
      );
      expect(req.url.host, 'api.brightdata.com');
      expect(req.url.path, '/request');
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['zone'], 'serp');
      expect(body['format'], 'json');
      expect(req.headers['authorization'], 'Bearer bd-token');
    },
  );

  test('BrightData 401 = error konfigurasi tanpa fallback', () async {
    final (client, requests) = _recordingClient(
      searxEmpty((request) async {
        return http.Response('unauthorized', 401);
      }),
    );
    final tool = WebSearchTool(
      searxngBaseUrl: 'http://127.0.0.1:1',
      ddgsEnabled: false,
      ddgHtmlEnabled: false,
      ddgLiteEnabled: false,
      wikipediaEnabled: false,
      brightdataApiKey: 'bd-token',
      client: client,
      ssrf: _NoopSsrf(),
    );

    final res = await _run(tool);

    expect(res.isError, isTrue);
    expect(res.content, contains('BrightData auth ditolak'));
    expect(requests.where((r) => r.url.host != '127.0.0.1'), hasLength(1));
  });

  test(
    'Apify: memetakan organicResults, token via header (bukan URL)',
    () async {
      final (client, requests) = _recordingClient(
        searxEmpty((request) async {
          return http.Response(
            jsonEncode([
              {
                'searchQuery': 'tes',
                'organicResults': [
                  {
                    'title': 'Hasil Apify',
                    'url': 'https://apify.example/a',
                    'description': 'cuplikan B',
                  },
                ],
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final tool = WebSearchTool(
        searxngBaseUrl: 'http://127.0.0.1:1',
        ddgsEnabled: false,
        ddgHtmlEnabled: false,
        ddgLiteEnabled: false,
        wikipediaEnabled: false,
        apifyApiKey: 'apify-token',
        apifyActor: 'apify~google-search-scraper',
        maxResults: 5,
        client: client,
        ssrf: _NoopSsrf(),
      );

      final res = await _run(tool);

      expect(res.isError, isFalse);
      expect(res.content, contains('Hasil Apify'));
      final req = requests.firstWhere((r) => r.url.host == 'api.apify.com');
      expect(req.url.host, 'api.apify.com');
      expect(
        req.url.path,
        '/v2/acts/apify~google-search-scraper/run-sync-get-dataset-items',
      );
      expect(req.url.queryParameters.containsKey('token'), isFalse);
      expect(req.headers['authorization'], 'Bearer apify-token');
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['queries'], 'tes');
    },
  );

  test('Apify: format lama `results` juga didukung', () async {
    final (client, _) = _recordingClient(
      searxEmpty((request) async {
        return http.Response(
          jsonEncode([
            {
              'results': [
                {'title': 'Hasil Lama', 'link': 'https://apify.example/lama'},
              ],
            },
          ]),
          200,
        );
      }),
    );
    final tool = WebSearchTool(
      searxngBaseUrl: 'http://127.0.0.1:1',
      ddgsEnabled: false,
      ddgHtmlEnabled: false,
      ddgLiteEnabled: false,
      wikipediaEnabled: false,
      apifyApiKey: 't',
      client: client,
      ssrf: _NoopSsrf(),
    );

    final res = await _run(tool);

    expect(res.isError, isFalse);
    expect(res.content, contains('Hasil Lama'));
    expect(res.content, contains('https://apify.example/lama'));
  });

  test('T7 default: berhenti di provider non-kosong pertama', () async {
    final (client, requests) = _recordingClient((request) async {
      final host = request.url.host;
      if (host == '127.0.0.1') {
        return http.Response(
          jsonEncode({
            'results': [
              {
                'title': 'SearXNG saja',
                'url': 'https://sx.example/a',
                'content': 'x',
              },
            ],
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'results': []}), 200);
    });
    final tool = WebSearchTool(
      searxngBaseUrl: 'http://127.0.0.1:8080',
      tavilyApiKey: 'tav',
      maxResults: 8,
      client: client,
      ssrf: _NoopSsrf(),
    );

    final res = await _run(tool);

    expect(res.content, contains('SearXNG saja'));
    expect(requests.map((r) => r.url.host), everyElement('127.0.0.1'));
  });

  test(
    'T7 mergeProviders: hasil lintas provider digabung + dedupe URL',
    () async {
      final (client, requests) = _recordingClient((request) async {
        final host = request.url.host;
        if (host == '127.0.0.1') {
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'title': 'A dari SearXNG',
                  'url': 'https://ex.example/a',
                  'content': 'x',
                },
                {
                  'title': 'B dari SearXNG',
                  'url': 'https://ex.example/b',
                  'content': 'x',
                },
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'results': [
              {
                'title': 'A duplikat',
                'url': 'https://ex.example/a',
                'content': 'x',
              },
              {
                'title': 'C dari Tavily',
                'url': 'https://ex.example/c',
                'content': 'x',
              },
            ],
          }),
          200,
        );
      });
      final tool = WebSearchTool(
        searxngBaseUrl: 'http://127.0.0.1:8080',
        tavilyApiKey: 'tav',
        mergeProviders: true,
        maxResults: 3,
        client: client,
        ssrf: _NoopSsrf(),
      );

      final res = await _run(tool);

      expect(res.content, contains('A dari SearXNG'));
      expect(res.content, contains('B dari SearXNG'));
      expect(res.content, contains('C dari Tavily'));
      expect(res.content, isNot(contains('A duplikat')));
      final hosts = requests.map((r) => r.url.host).toSet();
      expect(hosts, containsAll(['127.0.0.1', 'api.tavily.com']));
    },
  );
}
