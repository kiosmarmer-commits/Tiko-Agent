import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// Fase 2 — provider keyless resmi: Wikipedia (MediaWiki API), OpenAlex,
/// dan arXiv (Atom). Semua via MockClient, tanpa jaringan.
void main() {
  final session = Session(id: 's', channel: 'cli', userKey: 'u');
  ToolContext ctx() => ToolContext(session: session, workspacePath: '.');

  http.Response jsonResp(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  WebSearchTool tool(http.Client client) => WebSearchTool(
    searxngBaseUrl: 'http://127.0.0.1:1',
    ddgsEnabled: false,
    ddgHtmlEnabled: false,
    ddgLiteEnabled: false,
    client: client,
    ssrf: _NoopSsrf(),
  );

  group('Wikipedia', () {
    test(
      'W1: hasil pencarian diurai, snippet HTML di-strip, URL dibangun',
      () async {
        final client = MockClient((request) async {
          if (request.url.host == '127.0.0.1') {
            throw Exception('connection refused');
          }
          if (request.url.host == 'en.wikipedia.org') {
            expect(request.url.path, '/w/api.php');
            expect(request.url.queryParameters['action'], 'query');
            expect(request.url.queryParameters['list'], 'search');
            expect(request.url.queryParameters['srsearch'], 'shannon');
            return jsonResp({
              'query': {
                'search': [
                  {
                    'title': 'Claude Shannon',
                    'pageid': 35452,
                    'snippet':
                        'Pengembang <span class="searchmatch">teori</span> informasi',
                  },
                  {
                    'title': 'Information theory',
                    'pageid': 12345,
                    'snippet':
                        'Entropi sebagai ukuran <span class="searchmatch">informasi</span>',
                  },
                ],
              },
            });
          }
          return http.Response('not found', 404);
        });
        final res = await tool(
          client,
        ).run({'query': 'shannon', 'fetch_pages': false}, ctx());
        expect(res.isError, isFalse, reason: res.content);
        expect(res.content, contains('Claude Shannon'));
        expect(
          res.content,
          contains('https://en.wikipedia.org/wiki/Claude_Shannon'),
        );
        expect(res.content, contains('Pengembang teori informasi'));
        expect(res.content, isNot(contains('<span')));
      },
    );

    test(
      'W2: wikipedia 403 (keyless) → fallback eligible, chain lanjut',
      () async {
        final client = MockClient((request) async {
          if (request.url.host == '127.0.0.1') {
            throw Exception('connection refused');
          }
          if (request.url.host == 'en.wikipedia.org') {
            return http.Response('forbidden', 403);
          }
          if (request.url.host == 'api.duckduckgo.com') {
            return jsonResp({'RelatedTopics': []});
          }
          if (request.url.host == 'html.duckduckgo.com') {
            return _html('<div class="results-empty">kosong</div>');
          }
          if (request.url.host == 'lite.duckduckgo.com') {
            return _html('<table></table>');
          }
          return http.Response('not found', 404);
        });
        final res = await tool(
          client,
        ).run({'query': 'tes', 'fetch_pages': false}, ctx());
        expect(res.isError, isTrue);
        expect(res.content, contains('wikipedia'));
      },
    );
  });

  group('OpenAlex', () {
    test('O1: kategori science → works diurai, abstrak inverted index '
        'direkonstruksi, DOI dipakai sebagai URL', () async {
      final client = MockClient((request) async {
        if (request.url.host == '127.0.0.1') {
          throw Exception('connection refused');
        }
        if (request.url.host == 'api.openalex.org') {
          expect(request.url.path, '/works');
          expect(request.url.queryParameters['search'], 'entropy');
          return jsonResp({
            'results': [
              {
                'display_name': 'A Mathematical Theory of Communication',
                'doi': 'https://doi.org/10.1002/j.1538-7305.1948.tb01338.x',
                'id': 'https://openalex.org/W123',
                'abstract_inverted_index': {
                  'Recent': [0],
                  'work': [1],
                  'on': [2],
                  'information': [3, 9],
                  'theory': [4],
                  'of': [5],
                  'communication': [6],
                  'systems': [7],
                  'has': [8],
                  'content.': [10],
                },
              },
            ],
          });
        }
        return http.Response('not found', 404);
      });
      final res = await tool(client).run({
        'query': 'entropy',
        'categories': 'science',
        'fetch_pages': false,
      }, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('A Mathematical Theory of Communication'));
      expect(
        res.content,
        contains('https://doi.org/10.1002/j.1538-7305.1948.tb01338.x'),
      );
      expect(res.content, contains('Recent work on information'));
    });

    test('O2: kategori general → openalex tidak dicoba', () async {
      final hosts = <String>[];
      final client = MockClient((request) async {
        if (request.url.host == '127.0.0.1') {
          throw Exception('connection refused');
        }
        hosts.add(request.url.host);
        if (request.url.host == 'api.openalex.org') {
          fail('openalex tidak boleh dipanggil untuk kategori general');
        }
        if (request.url.host == 'api.duckduckgo.com') {
          return jsonResp({'RelatedTopics': []});
        }
        if (request.url.host == 'html.duckduckgo.com') {
          return _html(
            '<div class="result"><h2><a class="result__a" '
            'href="https://umum.example/a">Umum</a></h2></div>',
          );
        }
        return http.Response('not found', 404);
      });
      final t = WebSearchTool(
        searxngBaseUrl: 'http://127.0.0.1:1',
        ddgsEnabled: false,
        ddgHtmlEnabled: true,
        ddgLiteEnabled: false,
        client: client,
        ssrf: _NoopSsrf(),
      );
      final res = await t.run({'query': 'tes', 'fetch_pages': false}, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(hosts, isNot(contains('api.openalex.org')));
    });
  });

  group('arXiv', () {
    test('A1: Atom entry diurai — id sebagai URL, summary dirapikan', () async {
      final client = MockClient((request) async {
        if (request.url.host == '127.0.0.1') {
          throw Exception('connection refused');
        }
        if (request.url.host == 'export.arxiv.org') {
          expect(request.url.path, '/api/query');
          expect(request.url.queryParameters['search_query'], 'all:qubit');
          return http.Response(
            '<?xml version="1.0" encoding="UTF-8"?>\n'
            '<feed xmlns="http://www.w3.org/2005/Atom">\n'
            '  <entry>\n'
            '    <id>http://arxiv.org/abs/2401.00001v1</id>\n'
            '    <title>  Qubit\n    Error Correction  </title>\n'
            '    <summary>  Kami mengusulkan\n       skema koreksi\n'
            '       kesalahan qubit.  </summary>\n'
            '  </entry>\n'
            '</feed>',
            200,
            headers: {'content-type': 'application/atom+xml'},
          );
        }
        return http.Response('not found', 404);
      });
      final res = await tool(client).run({
        'query': 'qubit',
        'categories': 'science',
        'fetch_pages': false,
      }, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('Qubit Error Correction'));
      expect(res.content, contains('http://arxiv.org/abs/2401.00001v1'));
      expect(
        res.content,
        contains('Kami mengusulkan skema koreksi kesalahan qubit.'),
      );
    });

    test('A2: openalex gagal 500 → chain lanjut ke arxiv (science)', () async {
      final client = MockClient((request) async {
        if (request.url.host == '127.0.0.1') {
          throw Exception('connection refused');
        }
        if (request.url.host == 'api.openalex.org') {
          return http.Response('boom', 500);
        }
        if (request.url.host == 'export.arxiv.org') {
          return http.Response(
            '<feed><entry><id>http://arxiv.org/abs/1</id>'
            '<title>Fallback Paper</title><summary>abstrak</summary></entry></feed>',
            200,
          );
        }
        return http.Response('not found', 404);
      });
      final res = await tool(client).run({
        'query': 'tes',
        'categories': 'science',
        'fetch_pages': false,
      }, ctx());
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('Fallback Paper'));
    });
  });

  group('Kill switch', () {
    test('K1: wikipediaEnabled/openalexEnabled/arxivEnabled false → '
        'tidak ada yang dipanggil', () async {
      final client = MockClient((request) async {
        if (request.url.host == '127.0.0.1') {
          throw Exception('connection refused');
        }
        fail('tidak boleh ada request keluar: ${request.url.host}');
      });
      final t = WebSearchTool(
        searxngBaseUrl: 'http://127.0.0.1:1',
        ddgsEnabled: false,
        ddgHtmlEnabled: false,
        ddgLiteEnabled: false,
        wikipediaEnabled: false,
        openalexEnabled: false,
        arxivEnabled: false,
        client: client,
        ssrf: _NoopSsrf(),
      );
      final res = await t.run({
        'query': 'tes',
        'categories': 'science',
        'fetch_pages': false,
      }, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('Semua provider gagal'));
    });
  });
}

http.Response _html(String body) => http.Response.bytes(
  utf8.encode(body),
  200,
  headers: {'content-type': 'text/html; charset=utf-8'},
);

/// SsrfGuard yang selalu lolos agar tes tidak melakukan DNS lookup.
class _NoopSsrf extends SsrfGuard {
  @override
  Future<String?> checkUrl(String url) async => null;
}
