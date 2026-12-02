import 'dart:convert';
import 'dart:io';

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
  final session = Session(id: 's1', channel: 'cli', userKey: 'u1');
  late Directory workspace;
  late ToolContext ctx;

  setUp(() {
    workspace = Directory.systemTemp.createTempSync('file_browser_ws');
    ctx = ToolContext(session: session, workspacePath: workspace.path);
    Directory('${workspace.path}/src').createSync(recursive: true);
    File('${workspace.path}/src/main.dart')
        .writeAsStringSync('void main() {}\n// baris 2\n// baris 3\n');
    File('${workspace.path}/README.md').writeAsStringSync('# Tiko\n');
    File('${workspace.path}/data.json').writeAsStringSync('{"k": 1}');
  });

  tearDown(() {
    workspace.deleteSync(recursive: true);
  });

  Map<String, dynamic> jsonOf(ToolResult r) =>
      jsonDecode(r.content) as Map<String, dynamic>;

  group('FileBrowserTool', () {
    final tool = FileBrowserTool();

    test('tree: daftar entri dengan depth', () async {
      final r = await tool.run({'action': 'tree', 'depth': 2}, ctx);
      expect(r.isError, isFalse);
      final out = jsonOf(r);
      final names = (out['entries'] as List)
          .map((e) => (e as Map)['name'])
          .toSet();
      expect(names, containsAll(['src', 'README.md', 'data.json']));
      expect(names, contains('main.dart'));
    });

    test('stat: metadata file', () async {
      final r = await tool.run({'action': 'stat', 'path': 'README.md'}, ctx);
      expect(r.isError, isFalse);
      final out = jsonOf(r);
      expect(out['type'], 'file');
      expect(out['size'], greaterThan(0));
    });

    test('preview: offset/limit baris', () async {
      final r = await tool.run({
        'action': 'preview',
        'path': 'src/main.dart',
        'offset': 1,
        'limit': 2,
      }, ctx);
      expect(r.isError, isFalse);
      final out = jsonOf(r);
      expect(out['lines'], ['// baris 2', '// baris 3']);
      expect(out['offset'], 1);
    });

    test('preview: file besar di-cap byte', () async {
      final big = File('${workspace.path}/big.txt');
      big.writeAsStringSync(List.filled(200000, 'x').join());
      final toolSmall = FileBrowserTool(maxPreviewBytes: 1024);
      final r = await toolSmall.run({'action': 'preview', 'path': 'big.txt'}, ctx);
      expect(r.isError, isFalse);
      expect(jsonOf(r)['truncated_bytes'], isTrue);
    });

    test('glob: pola sederhana', () async {
      final r = await tool.run({'action': 'glob', 'pattern': '**/*.dart'}, ctx);
      expect(r.isError, isFalse);
      final matches = (jsonOf(r)['matches'] as List).cast<String>();
      expect(matches, contains('src/main.dart'));
      expect(matches, isNot(contains('README.md')));
    });

    test('path traversal ditolak fail-closed', () async {
      final r = await tool.run({'action': 'stat', 'path': '../../etc/passwd'}, ctx);
      expect(r.isError, isTrue);
    });

    test('preview direktori ditolak', () async {
      final r = await tool.run({'action': 'preview', 'path': 'src'}, ctx);
      expect(r.isError, isTrue);
    });

    test('action tak dikenal = error', () async {
      final r = await tool.run({'action': 'write'}, ctx);
      expect(r.isError, isTrue);
    });
  });

  group('FirecrawlAnyDocTool', () {
    test('fail-closed tanpa API key', () async {
      final tool = FirecrawlAnyDocTool(
        apiKey: '',
        baseUrl: 'https://api.firecrawl.test',
        httpClient: MockClient((_) async => http.Response('{}', 200)),
        ssrf: _NoopSsrf(),
      );
      final r = await tool.run({'url': 'https://example.test/doc.pdf'}, ctx);
      expect(r.isError, isTrue);
      expect(jsonOf(r)['error'], contains('API key'));
    });

    test('POST /v1/scrape formats markdown dan ekstrak data.markdown',
        () async {
      final requests = <http.Request>[];
      final tool = FirecrawlAnyDocTool(
        apiKey: 'fc-test',
        baseUrl: 'https://api.firecrawl.test',
        httpClient: MockClient((req) async {
          requests.add(req);
          return http.Response(
              jsonEncode({
                'url': 'https://example.test/doc.pdf',
                'data': {
                  'markdown': '# Judul Dokumen\n\nIsi markdown.',
                  'metadata': {'title': 'Dokumen'},
                },
              }),
              200);
        }),
        ssrf: _NoopSsrf(),
      );
      final r = await tool.run({'url': 'https://example.test/doc.pdf'}, ctx);
      expect(r.isError, isFalse);
      expect(requests.single.method, 'POST');
      expect(requests.single.url.toString(),
          'https://api.firecrawl.test/v1/scrape');
      expect(requests.single.headers['Authorization'], 'Bearer fc-test');
      final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
      expect(body['url'], 'https://example.test/doc.pdf');
      expect(body['formats'], ['markdown']);
      expect(body['only_main_content'], isTrue);
      final out = jsonOf(r);
      expect(out['markdown'], contains('Judul Dokumen'));
    });

    test('HTTP >= 400 fail-closed', () async {
      final tool = FirecrawlAnyDocTool(
        apiKey: 'fc-test',
        baseUrl: 'https://api.firecrawl.test',
        httpClient: MockClient((_) async => http.Response('{}', 429)),
        ssrf: _NoopSsrf(),
      );
      final r = await tool.run({'url': 'https://example.test'}, ctx);
      expect(r.isError, isTrue);
      expect(jsonOf(r)['error'], contains('HTTP 429'));
    });

    test('markdown kosong = error', () async {
      final tool = FirecrawlAnyDocTool(
        apiKey: 'fc-test',
        baseUrl: 'https://api.firecrawl.test',
        httpClient: MockClient((_) async =>
            http.Response(jsonEncode({'data': {'markdown': ''}}), 200)),
        ssrf: _NoopSsrf(),
      );
      final r = await tool.run({'url': 'https://example.test'}, ctx);
      expect(r.isError, isTrue);
      expect(jsonOf(r)['error'], contains('markdown'));
    });
  });
}
