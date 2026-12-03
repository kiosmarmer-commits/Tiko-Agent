import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// GUI-P0 Integrations: GET /v1/integrations, GET/POST/DELETE `/v1/feeds*`,
/// POST `/v1/feeds/<id>/check`, GET /v1/digest — pola callback-null (501),
/// validasi url, masking secret di status integrasi.
void main() {
  late HttpApiServer server;
  late FeedWatchlistRegistry registry;
  late String watchPath;
  late int lastChecked;

  setUp(() async {
    final tmp = await Directory.systemTemp.createTemp('feedsapi');
    addTearDown(() => tmp.delete(recursive: true));
    watchPath = '${tmp.path}/feeds_watch.json';
    registry = FeedWatchlistRegistry(path: watchPath);
    lastChecked = -1;
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      integrationsProvider: () async => {
            'ok': true,
            'github_webhook': {
              'active': true,
              'route': '/webhooks/github',
              'secret_env': 'GITHUB_WEBHOOK_SECRET',
            },
            'webhooks_in': [
              {
                'id': 'ci',
                'mode': 'session',
                'target': 'ops',
                'secret_masked': '****xyz9',
              },
            ],
            'feeds': {'count': registry.list().length, 'max': 100},
          },
      feedsProvider: () async => {
            'ok': true,
            'feeds': [for (final e in registry.list()) e.toJson()],
          },
      feedAddHandler: (url) async => registry.add(url).toJson(),
      feedDeleteHandler: (id) async => registry.remove(id),
      feedCheckHandler: (id) async {
        lastChecked = registry.list().indexWhere((e) => e.id == id);
        if (lastChecked < 0) {
          throw ApiRequestException(404, 'not_found', 'feed tidak ditemukan');
        }
        return {
          'status': 'ok',
          'content': '{"ok":true,"new_count":0,"items":[]}',
        };
      },
      digestProvider: () async =>
          {'ok': true, 'digest': '📰 Digest harian — 2026-12-02'},
    );
    await server.start();
  });

  tearDown(() async {
    await server.stop();
  });

  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    Object? body,
    bool auth = true,
  }) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('http://127.0.0.1:${server.boundPort}$path');
      final request = await client.openUrl(method, uri);
      request.headers.set('content-type', 'application/json');
      if (auth) {
        request.headers.set(
          'authorization',
          'Bearer manager-token-0123456789abcdef',
        );
      }
      if (body != null) request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      return {
        'status': response.statusCode,
        'body': text.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(text) as Map<String, dynamic>,
      };
    } finally {
      client.close(force: true);
    }
  }

  test('GET /v1/integrations → status masked + github webhook', () async {
    final r = await send('GET', '/v1/integrations');
    expect(r['status'], 200);
    expect(r['body']['github_webhook']['active'], isTrue);
    final wh = (r['body']['webhooks_in'] as List).single
        as Map<String, dynamic>;
    expect(wh['secret_masked'], '****xyz9');
    expect(wh.toString().contains('secret":'), isFalse);
  });

  test('CRUD feeds: add → list → check → delete', () async {
    final added = await send(
      'POST',
      '/v1/feeds',
      body: {'url': 'https://contoh.test/feed.xml'},
    );
    expect(added['status'], 200);
    final id = added['body']['id'] as String;
    expect(id, hasLength(16));

    final dup = await send(
      'POST',
      '/v1/feeds',
      body: {'url': 'https://contoh.test/feed.xml'},
    );
    expect(dup['body']['id'], id);

    final listed = await send('GET', '/v1/feeds');
    expect((listed['body']['feeds'] as List).length, 1);

    final checked = await send('POST', '/v1/feeds/$id/check');
    expect(checked['status'], 200);
    expect(checked['body']['status'], 'ok');
    expect(lastChecked, 0);

    final deleted = await send('DELETE', '/v1/feeds/$id');
    expect(deleted['status'], 200);
    final gone = await send('DELETE', '/v1/feeds/$id');
    expect(gone['status'], 404);
  });

  test('POST /v1/feeds url invalid → 400', () async {
    final r1 = await send('POST', '/v1/feeds', body: {'url': 'ftp://x/f'});
    final r2 = await send('POST', '/v1/feeds', body: {'url': 'not a url'});
    final r3 = await send('POST', '/v1/feeds', body: {'nope': 1});
    expect(r1['status'], 400);
    expect(r2['status'], 400);
    expect(r3['status'], 400);
  });

  test('feed tidak ada saat check → 404', () async {
    final r = await send('POST', '/v1/feeds/deadbeefdeadbeef/check');
    expect(r['status'], 404);
  });

  test('GET /v1/digest → teks digest', () async {
    final r = await send('GET', '/v1/digest');
    expect(r['status'], 200);
    expect(r['body']['digest'], contains('Digest harian'));
  });

  test('callback null → 501', () async {
    final bare = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
    );
    await bare.start();
    addTearDown(bare.stop);
    final client = HttpClient();
    try {
      for (final spec in [
        ['GET', '/v1/integrations'],
        ['GET', '/v1/feeds'],
        ['GET', '/v1/digest'],
      ]) {
        final req = await client.openUrl(
          spec[0],
          Uri.parse('http://127.0.0.1:${bare.boundPort}${spec[1]}'),
        );
        req.headers.set('authorization', 'Bearer manager-token-0123456789abcdef');
        final res = await req.close();
        expect(res.statusCode, 501, reason: spec[1]);
        await res.drain<void>();
      }
    } finally {
      client.close(force: true);
    }
  });

  test('registry: fail-soft file korup, cap, validasi url', () {
    File(watchPath).writeAsStringSync('{korup');
    expect(registry.list(), isEmpty);
    expect(FeedWatchlistRegistry.validFeedUrl('https://a.dev/f'), isTrue);
    expect(FeedWatchlistRegistry.validFeedUrl('ftp://a.dev/f'), isFalse);
    final capped = FeedWatchlistRegistry(path: watchPath, maxEntries: 1);
    capped.add('https://a.dev/1');
    expect(() => capped.add('https://a.dev/2'), throwsStateError);
  });
}
