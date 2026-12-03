// Test github_read / github_comment (integrasi P0): fail-closed tanpa
// token, validasi repo, list/detail/komentar via HTTP ter-inject, dan
// komentar 201. Deterministik — tanpa jaringan eksternal.

import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

final session = Session(id: 's1', channel: 'test', userKey: 'u1');
final ctx = ToolContext(session: session, workspacePath: '.');

void main() {
  group('validasi input', () {
    test('repo invalid ditolak', () async {
      var calls = 0;
      final tool = GithubReadTool(http: (_, __, ___, ____) async {
        calls++;
        return (200, '[]');
      });
      final r = await tool.run({'repo': '../evil', 'kind': 'issues'}, ctx);
      expect(r.isError, isTrue);
      expect(calls, 0);
    });

    test('kind invalid ditolak', () async {
      final tool = GithubReadTool(http: (_, __, ___, ____) async => (200, '[]'));
      final r = await tool.run({'repo': 'a/b', 'kind': 'wiki'}, ctx);
      expect(r.isError, isTrue);
    });

    test('kind=issue tanpa number ditolak', () async {
      final tool = GithubReadTool(http: (_, __, ___, ____) async => (200, '{}'));
      final r = await tool.run({'repo': 'a/b', 'kind': 'issue'}, ctx);
      expect(r.isError, isTrue);
    });

    test('state invalid ditolak', () async {
      final tool = GithubReadTool(http: (_, __, ___, ____) async => (200, '[]'));
      final r = await tool.run(
          {'repo': 'a/b', 'kind': 'issues', 'state': 'weird'}, ctx);
      expect(r.isError, isTrue);
    });
  });

  group('fail-closed token', () {
    test('github_read tanpa token ditolak', () async {
      final tool = const GithubReadTool(token: null, http: _okHttp);
      final r = await tool.run({'repo': 'a/b', 'kind': 'issues'}, ctx);
      expect(r.isError, isTrue);
      expect(r.content, contains('GITHUB_TOKEN'));
    });

    test('github_comment tanpa token ditolak', () async {
      final tool = const GithubCommentTool(token: '', http: _okHttp);
      final r = await tool.run(
          {'repo': 'a/b', 'number': 1, 'body': 'halo'}, ctx);
      expect(r.isError, isTrue);
      expect(r.content, contains('fail-closed'));
    });
  });

  group('github_read', () {
    test('list issues → JSON ringkas per item', () async {
      final calls = <Uri>[];
      final tool = GithubReadTool(
        token: 'tok',
        http: (method, uri, headers, body) async {
          calls.add(uri);
          return (200, jsonEncode([
            {
              'number': 7,
              'title': 'bug A',
              'state': 'open',
              'user': {'login': 'alice'},
              'labels': [
                {'name': 'P0'},
                {'name': 'bug'},
              ],
              'html_url': 'https://github.com/a/b/issues/7',
              'body': 'x' * 900,
              'created_at': '2026-01-01T00:00:00Z',
            },
          ]));
        },
      );
      final r = await tool.run(
          {'repo': 'a/b', 'kind': 'issues', 'state': 'all'}, ctx);
      expect(r.isError, isFalse);
      final decoded = jsonDecode(r.content) as List<dynamic>;
      expect(decoded.single['number'], 7);
      expect(decoded.single['labels'] as List, contains('P0'));
      expect((decoded.single['body'] as String).length, lessThanOrEqualTo(500));
      expect(calls.single.path, '/repos/a/b/issues');
      expect(calls.single.queryParameters['state'], 'all');
    });

    test('detail issue + komentar di-merge', () async {
      final paths = <String>[];
      final tool = GithubReadTool(
        token: 'tok',
        http: (method, uri, headers, body) async {
          paths.add(uri.path);
          if (uri.path.endsWith('/comments')) {
            return (200, jsonEncode([
              {
                'user': {'login': 'bob'},
                'body': 'siap dikerjakan',
                'created_at': '2026-01-02T00:00:00Z',
              },
            ]));
          }
          return (200, jsonEncode({
            'number': 7,
            'title': 'bug A',
            'state': 'open',
            'user': {'login': 'alice'},
            'html_url': 'https://github.com/a/b/issues/7',
          }));
        },
      );
      final r = await tool.run(
          {'repo': 'a/b', 'kind': 'issue', 'number': 7, 'comments': true}, ctx);
      expect(r.isError, isFalse);
      final decoded = jsonDecode(r.content) as Map<String, dynamic>;
      expect(decoded['number'], 7);
      final comments = decoded['comments'] as List;
      expect(comments.single['user'], 'bob');
      expect(paths, hasLength(2));
      expect(paths.last, '/repos/a/b/issues/7/comments');
    });

    test('HTTP error → isError dengan status', () async {
      final tool = GithubReadTool(
        token: 'tok',
        http: (method, uri, headers, body) async => (404, '{"message":"Not Found"}'),
      );
      final r = await tool.run({'repo': 'a/b', 'kind': 'issues'}, ctx);
      expect(r.isError, isTrue);
      expect(r.content, contains('404'));
    });
  });

  group('github_comment', () {
    test('201 → ok + comment_url, body dikirim JSON', () async {
      String? sentBody;
      final tool = GithubCommentTool(
        token: 'tok',
        http: (method, uri, headers, body) async {
          sentBody = body;
          return (201, jsonEncode({
            'html_url': 'https://github.com/a/b/issues/7#issuecomment-1',
          }));
        },
      );
      final r = await tool.run(
          {'repo': 'a/b', 'number': 7, 'body': 'catatan'}, ctx);
      expect(r.isError, isFalse);
      final decoded = jsonDecode(r.content) as Map<String, dynamic>;
      expect(decoded['ok'], isTrue);
      expect(decoded['number'], 7);
      expect(decoded['comment_url'], contains('#issuecomment'));
      expect(jsonDecode(sentBody!)['body'], 'catatan');
    });

    test('body kosong/terlalu panjang ditolak', () async {
      final tool = const GithubCommentTool(token: 'tok', http: _okHttp);
      final r1 = await tool.run({'repo': 'a/b', 'number': 1, 'body': ''}, ctx);
      final r2 = await tool.run(
          {'repo': 'a/b', 'number': 1, 'body': 'x' * 8001}, ctx);
      expect(r1.isError, isTrue);
      expect(r2.isError, isTrue);
    });

    test('bukan 201 → error', () async {
      final tool = const GithubCommentTool(
        token: 'tok',
        http: _forbiddenHttp,
      );
      final r = await tool.run(
          {'repo': 'a/b', 'number': 1, 'body': 'halo'}, ctx);
      expect(r.isError, isTrue);
      expect(r.content, contains('403'));
    });
  });
}

Future<(int, String)> _okHttp(
  String method,
  Uri uri,
  Map<String, String> headers,
  String? body,
) async =>
    (200, '[]');

Future<(int, String)> _forbiddenHttp(
  String method,
  Uri uri,
  Map<String, String> headers,
  String? body,
) async =>
    (403, '{"message":"Forbidden"}');
