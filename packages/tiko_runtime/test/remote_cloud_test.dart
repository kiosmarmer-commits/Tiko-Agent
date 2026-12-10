import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  group('TikoRemoteClient remote cloud agent (docs/49)', () {
    late HttpServer server;
    late TikoRemoteClient client;
    final seen = <String>[];
    var failAll = false;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      seen.clear();
      failAll = false;
      client = TikoRemoteClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        token: 'tok',
      );
      server.listen((req) async {
        final key = '${req.method} ${req.uri.path}'
            '${req.uri.query.isEmpty ? '' : '?${req.uri.query}'}';
        seen.add(key);
        expect(req.headers.value('Authorization'), 'Bearer tok');
        final body = await utf8.decoder.bind(req).join();
        if (failAll) {
          req.response.statusCode = 500;
          req.response.write('boom');
          await req.response.close();
          return;
        }
        switch (key) {
          case 'GET /v1/status':
            req.response.write(jsonEncode({'ok': true, 'uptime': 12}));
          case 'GET /v1/sessions':
            req.response.write(jsonEncode({
              'sessions': [
                {'key': 'cli:1', 'title': 'satu'},
                {'key': 'cli:2', 'title': 'dua'},
              ],
            }));
          case 'GET /v1/swarm/snapshot':
            req.response.statusCode = 404;
            req.response.write(jsonEncode({'error': 'no snapshot'}));
          case 'GET /v1/teams':
            req.response.write(jsonEncode({
              'teams': [
                {'id': 't1', 'name': 'riset'},
              ],
            }));
          case 'POST /v1/teams/run':
            expect(jsonDecode(body)['goal'], 'uji goal');
            req.response.write(jsonEncode({'run_id': 'r1', 'ok': true}));
          case 'POST /v1/teams/runs/cancel':
            expect(jsonDecode(body)['run_id'], 'r1');
            req.response.write(
                jsonEncode({'ok': true, 'run_id': 'r1', 'cancel_requested': true}));
          case 'GET /v1/events?limit=5':
            req.response.write(jsonEncode({
              'events': [
                {'type': 'chat.delta', 'data': {'n': 1}},
              ],
            }));
          default:
            req.response.statusCode = 500;
            req.response.write('route stub tidak dikenal: $key');
        }
        await req.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test('status() mengembalikan map daemon', () async {
      final st = await client.status();
      expect(st, {'ok': true, 'uptime': 12});
      expect(seen.single, 'GET /v1/status');
    });

    test('sessions() filter list sessions', () async {
      final items = await client.sessions();
      expect(items, hasLength(2));
      expect(items.first['key'], 'cli:1');
    });

    test('swarmSnapshot() null bila 404', () async {
      expect(await client.swarmSnapshot(), isNull);
      expect(seen.single, 'GET /v1/swarm/snapshot');
    });

    test('teams() filter list teams', () async {
      final items = await client.teams();
      expect(items.single['id'], 't1');
    });

    test('teamRun + cancelTeamRun POST body JSON', () async {
      final run = await client.teamRun({'goal': 'uji goal'});
      expect(run['run_id'], 'r1');
      final cancel = await client.cancelTeamRun({'run_id': 'r1'});
      expect(cancel['cancel_requested'], isTrue);
      expect(seen, contains('POST /v1/teams/run'));
      expect(seen, contains('POST /v1/teams/runs/cancel'));
    });

    test('events(limit) memakai query limit', () async {
      final items = await client.events(limit: 5);
      expect(items.single['type'], 'chat.delta');
      expect(seen.single, 'GET /v1/events?limit=5');
    });

    test('HTTP 500 melempar HttpException (fail-closed)', () async {
      failAll = true;
      await expectLater(client.sessions(), throwsA(isA<HttpException>()));
    });
  });
}
