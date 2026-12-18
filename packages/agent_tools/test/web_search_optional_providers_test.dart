import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

class _NoopSsrf extends SsrfGuard {
  @override
  Future<String?> checkUrl(String url) async => null;
}

void main() {
  final session = Session(id: 's', channel: 'cli', userKey: 'u');
  ToolContext ctx() => ToolContext(session: session, workspacePath: '.');

  http.Response jsonResp(Object body) => http.Response(
    jsonEncode(body),
    200,
    headers: {'content-type': 'application/json'},
  );

  WebSearchTool tool(
    http.Client client, {
    bool ddgJs = false,
    bool wikidata = false,
    bool dbpedia = false,
  }) => WebSearchTool(
    searxngBaseUrl: 'http://127.0.0.1:1',
    ddgsEnabled: false,
    ddgHtmlEnabled: false,
    ddgLiteEnabled: false,
    wikipediaEnabled: false,
    openalexEnabled: false,
    arxivEnabled: false,
    ddgJsEnabled: ddgJs,
    wikidataEnabled: wikidata,
    dbpediaEnabled: dbpedia,
    client: client,
    ssrf: _NoopSsrf(),
  );

  test('DDG JS opsional mengirim form d.js dan mengurai JSON', () async {
    final client = MockClient((request) async {
      if (request.url.host == '127.0.0.1') {
        throw Exception('connection refused');
      }
      if (request.url.host == 'html.duckduckgo.com') {
        expect(request.method, 'POST');
        expect(request.body, contains('api=d.js'));
        expect(request.body, contains('o=json'));
        return jsonResp({
          'results': [
            {
              'title': 'Hasil JS',
              'url': 'https://js.example/one',
              'snippet': 'Cuplikan JS',
            },
          ],
        });
      }
      return http.Response('not found', 404);
    });
    final res = await tool(
      client,
      ddgJs: true,
    ).run({'query': 'tes', 'fetch_pages': false}, ctx());
    expect(res.isError, isFalse, reason: res.content);
    expect(res.content, contains('Hasil JS'));
    expect(res.content, contains('https://js.example/one'));
  });

  test('Wikidata opsional mengurai pencarian MediaWiki', () async {
    final client = MockClient((request) async {
      if (request.url.host == '127.0.0.1') {
        throw Exception('connection refused');
      }
      if (request.url.host == 'www.wikidata.org') {
        expect(request.url.path, '/w/api.php');
        return jsonResp({
          'query': {
            'search': [
              {
                'title': 'Q42',
                'snippet': 'Artefak <span class="searchmatch">manusia</span>',
              },
            ],
          },
        });
      }
      return http.Response('not found', 404);
    });
    final res = await tool(
      client,
      wikidata: true,
    ).run({'query': 'Douglas Adams', 'fetch_pages': false}, ctx());
    expect(res.isError, isFalse, reason: res.content);
    expect(res.content, contains('Q42'));
    expect(res.content, contains('https://www.wikidata.org/wiki/Q42'));
    expect(res.content, contains('Artefak manusia'));
  });

  test('DBpedia opsional mengurai Lookup API', () async {
    final client = MockClient((request) async {
      if (request.url.host == '127.0.0.1') {
        throw Exception('connection refused');
      }
      if (request.url.host == 'lookup.dbpedia.org') {
        expect(request.url.path, '/api/search');
        expect(request.url.queryParameters['query'], 'Bandung');
        return jsonResp({
          'results': [
            {
              'label': 'Bandung',
              'uri': 'https://dbpedia.org/resource/Bandung',
              'comment': 'Kota di Jawa Barat',
            },
          ],
        });
      }
      return http.Response('not found', 404);
    });
    final res = await tool(
      client,
      dbpedia: true,
    ).run({'query': 'Bandung', 'fetch_pages': false}, ctx());
    expect(res.isError, isFalse, reason: res.content);
    expect(res.content, contains('Bandung'));
    expect(res.content, contains('https://dbpedia.org/resource/Bandung'));
    expect(res.content, contains('Kota di Jawa Barat'));
  });
}
