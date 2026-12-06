import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  late Session session;

  setUp(() {
    session = Session(id: 's', channel: 'cli', userKey: 'u');
  });

  ToolContext ctx() => ToolContext(session: session, workspacePath: '.');

  http.Client mock(Future<http.Response> Function(http.Request req) handler) =>
      MockClient(handler);

  test('pub: sukses menampilkan versi dan deskripsi', () async {
    final tool = PkgLookupTool(
      client: mock((req) async {
        expect(req.url.host, 'pub.dev');
        expect(req.url.path, '/api/packages/http');
        return http.Response(
          jsonEncode({
            'name': 'http',
            'latest': {
              'version': '1.2.0',
              'published': '2024-01-01T00:00:00.000Z',
              'pubspec': {
                'description': 'A composable, Future-based library',
                'sdk': {'dart': '>=3.0.0 <4.0.0'},
              },
            },
          }),
          200,
        );
      }),
    );
    final r = await tool.run({'ecosystem': 'pub', 'package': 'http'}, ctx());
    expect(r.isError, isFalse, reason: r.content);
    expect(r.content, contains('name: http'));
    expect(r.content, contains('version: 1.2.0'));
    expect(r.content, contains('description: A composable'));
    expect(r.content, contains('url: https://pub.dev/packages/http'));
  });

  test('npm: sukses dengan dist-tags untuk respons full registry', () async {
    final tool = PkgLookupTool(
      client: mock((req) async {
        expect(req.url.host, 'registry.npmjs.org');
        return http.Response(
          jsonEncode({
            'name': 'left-pad',
            'dist-tags': {'latest': '1.3.0'},
            'description': 'String left pad',
            'license': 'WTFPL',
          }),
          200,
        );
      }),
    );
    final r =
        await tool.run({'ecosystem': 'npm', 'package': 'left-pad'}, ctx());
    expect(r.isError, isFalse, reason: r.content);
    expect(r.content, contains('version: 1.3.0'));
    expect(r.content, contains('dist-tags: latest=1.3.0'));
  });

  test('pypi: sukses dengan info dan jumlah file index', () async {
    final tool = PkgLookupTool(
      client: mock((req) async {
        expect(req.url.host, 'pypi.org');
        return http.Response(
          jsonEncode({
            'info': {
              'name': 'requests',
              'version': '2.31.0',
              'summary': 'Python HTTP for Humans.',
              'license': 'Apache-2.0',
              'project_urls': {'Source': 'https://github.com/x'},
            },
            'urls': [
              {'filename': 'a.whl'},
              {'filename': 'a.tar.gz'},
            ],
          }),
          200,
        );
      }),
    );
    final r =
        await tool.run({'ecosystem': 'pypi', 'package': 'requests'}, ctx());
    expect(r.isError, isFalse, reason: r.content);
    expect(r.content, contains('version: 2.31.0'));
    expect(r.content, contains('files_on_index: 2'));
  });

  test('versi spesifik diteruskan ke URL', () async {
    final tool = PkgLookupTool(
      client: mock((req) async {
        expect(req.url.path, '/api/packages/http/1.0.0');
        return http.Response(
          jsonEncode({
            'name': 'http',
            'version': '1.0.0',
            'pubspec': {'description': 'versi lama'},
          }),
          200,
        );
      }),
    );
    final r = await tool.run(
        {'ecosystem': 'pub', 'package': 'http', 'version': '1.0.0'}, ctx());
    expect(r.isError, isFalse, reason: r.content);
    expect(r.content, contains('version: 1.0.0'));
  });

  test('404 -> pesan paket tidak ditemukan', () async {
    final tool = PkgLookupTool(
      client: mock((req) async => http.Response('not found', 404)),
    );
    final r = await tool.run(
        {'ecosystem': 'npm', 'package': 'paket-hantu'}, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('paket tidak ditemukan di npm: paket-hantu'));
  });

  test('error server lain -> pesan HTTP', () async {
    final tool = PkgLookupTool(
      client: mock((req) async => http.Response('boom', 500)),
    );
    final r = await tool.run({'ecosystem': 'pub', 'package': 'http'}, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('HTTP 500'));
  });

  test('nama paket invalid -> ditolak tanpa request jaringan', () async {
    var called = false;
    final tool = PkgLookupTool(
      client: mock((req) async {
        called = true;
        return http.Response('{}', 200);
      }),
    );
    final r = await tool.run({'ecosystem': 'pub', 'package': 'a b; rm'}, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('nama paket tidak valid'));
    expect(called, isFalse);
  });

  test('ecosystem tidak dikenal -> error', () async {
    final tool = PkgLookupTool(
      client: mock((req) async => http.Response('{}', 200)),
    );
    final r = await tool.run(
        {'ecosystem': 'gem', 'package': 'rails'}, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('ecosystem'));
  });
}
