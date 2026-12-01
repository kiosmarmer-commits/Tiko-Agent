import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

void main() {
  test('POST /v1/mission/execute: report 200, 501 tanpa callback', () async {
    Future<Map<String, dynamic>> send(
      HttpApiServer server,
      String path, {
      Object? body,
    }) async {
      final client = HttpClient();
      try {
        final request = await client.openUrl(
          'POST',
          Uri.parse('http://127.0.0.1:${server.boundPort}$path'),
        );
        request.headers.set(
          'authorization',
          'Bearer manager-token-0123456789abcdef',
        );
        request.headers.set('content-type', 'application/json');
        if (body != null) request.add(utf8.encode(jsonEncode(body)));
        final response = await request.close();
        final text = await response.transform(utf8.decoder).join();
        return {
          'status': response.statusCode,
          'body': text.isEmpty ? <String, dynamic>{} : jsonDecode(text),
        };
      } finally {
        client.close(force: true);
      }
    }

    final configured = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      missionExecutor: (cardId) async => {
        'ok': true,
        'success': true,
        if (cardId != null) 'card_id': cardId,
        'summary': 'selesai',
      },
      missionScanner: () async => {'ok': true, 'added_card_ids': <String>[]},
    );
    await configured.start();
    try {
      final withCard = await send(configured, '/v1/mission/execute',
          body: {'card_id': 'c1'});
      expect(withCard['status'], 200);
      expect(withCard['body']['card_id'], 'c1');
      expect(withCard['body']['success'], isTrue);

      final auto = await send(configured, '/v1/mission/execute');
      expect(auto['status'], 200);
      expect(auto['body']['ok'], isTrue);
      expect(auto['body'].containsKey('card_id'), isFalse);

      final badBody = await send(configured, '/v1/mission/execute',
          body: 'bukan-json');
      expect(badBody['status'], 400);

      final scan = await send(configured, '/v1/mission/scan');
      expect(scan['status'], 200);
      expect(scan['body']['ok'], isTrue);
    } finally {
      await configured.stop();
    }

    final bare = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
    );
    await bare.start();
    try {
      final r = await send(bare, '/v1/mission/execute');
      expect(r['status'], 501);
      expect(r['body']['code'], 'not_implemented');
      final scanBare = await send(bare, '/v1/mission/scan');
      expect(scanBare['status'], 501);
    } finally {
      await bare.stop();
    }
  });

  _autopilotTests();
  _retentionTests();
}

void _retentionTests() {
  test('GET /v1/mission/retention + POST reset: 200, 501 tanpa callback',
      () async {
    Future<Map<String, dynamic>> send(
      HttpApiServer server,
      String method,
      String path, {
      Object? body,
    }) async {
      final client = HttpClient();
      try {
        final request = await client.openUrl(
          method,
          Uri.parse('http://127.0.0.1:${server.boundPort}$path'),
        );
        request.headers.set(
          'authorization',
          'Bearer manager-token-0123456789abcdef',
        );
        request.headers.set('content-type', 'application/json');
        if (body != null) request.add(utf8.encode(jsonEncode(body)));
        final response = await request.close();
        final text = await response.transform(utf8.decoder).join();
        return {
          'status': response.statusCode,
          'body': text.isEmpty ? <String, dynamic>{} : jsonDecode(text),
        };
      } finally {
        client.close(force: true);
      }
    }

    final configured = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      missionRetentionProvider: () async => {
            'enabled': true,
            'max_followups_per_source': 3,
            'cooldown_sec': 0,
            'entries': [
              {
                'key': 'kanban_failed|c1',
                'added': 3,
                'last_add_ms': 1,
                'notified': true,
              },
            ],
          },
      missionRetentionReset: (key) async => key == null ? 2 : 1,
    );
    await configured.start();
    try {
      final list = await send(configured, 'GET', '/v1/mission/retention');
      expect(list['status'], 200);
      expect(list['body']['enabled'], isTrue);
      expect((list['body']['entries'] as List), hasLength(1));

      final resetAll =
          await send(configured, 'POST', '/v1/mission/retention/reset');
      expect(resetAll['status'], 200);
      expect(resetAll['body']['removed'], 2);

      final resetOne = await send(configured, 'POST',
          '/v1/mission/retention/reset',
          body: {'key': 'kanban_failed|c1'});
      expect(resetOne['status'], 200);
      expect(resetOne['body']['removed'], 1);

      final badBody = await send(configured, 'POST',
          '/v1/mission/retention/reset',
          body: 'bukan-json');
      expect(badBody['status'], 400);
      final badKey = await send(configured, 'POST',
          '/v1/mission/retention/reset',
          body: {'key': 7});
      expect(badKey['status'], 400);
    } finally {
      await configured.stop();
    }

    final bare = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
    );
    await bare.start();
    try {
      final r = await send(bare, 'GET', '/v1/mission/retention');
      expect(r['status'], 501);
      final r2 =
          await send(bare, 'POST', '/v1/mission/retention/reset');
      expect(r2['status'], 501);
    } finally {
      await bare.stop();
    }
  });
}

void _autopilotTests() {
  test('GET /v1/mission/autopilot + pause/resume: 200, 501 tanpa callback',
      () async {
    Future<Map<String, dynamic>> send(
      HttpApiServer server,
      String method,
      String path,
    ) async {
      final client = HttpClient();
      try {
        final request = await client.openUrl(
          method,
          Uri.parse('http://127.0.0.1:${server.boundPort}$path'),
        );
        request.headers.set(
          'authorization',
          'Bearer manager-token-0123456789abcdef',
        );
        final response = await request.close();
        final text = await response.transform(utf8.decoder).join();
        return {
          'status': response.statusCode,
          'body': text.isEmpty ? <String, dynamic>{} : jsonDecode(text),
        };
      } finally {
        client.close(force: true);
      }
    }

    var paused = false;
    final configured = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      missionAutopilotSnapshot: () async => {
            'enabled': true,
            'paused': paused,
            'ticks': 3,
          },
      missionAutopilotPause: () async {
        paused = true;
        return true;
      },
      missionAutopilotResume: () async {
        paused = false;
        return true;
      },
    );
    await configured.start();
    try {
      final status = await send(configured, 'GET', '/v1/mission/autopilot');
      expect(status['status'], 200);
      expect(status['body']['enabled'], isTrue);
      expect(status['body']['paused'], isFalse);

      final pause = await send(configured, 'POST',
          '/v1/mission/autopilot/pause');
      expect(pause['status'], 200);
      expect(pause['body']['paused'], isTrue);

      final after = await send(configured, 'GET', '/v1/mission/autopilot');
      expect(after['body']['paused'], isTrue);

      final resume = await send(configured, 'POST',
          '/v1/mission/autopilot/resume');
      expect(resume['status'], 200);
      expect(resume['body']['paused'], isFalse);
    } finally {
      await configured.stop();
    }

    final bare = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
    );
    await bare.start();
    try {
      final r = await send(bare, 'GET', '/v1/mission/autopilot');
      expect(r['status'], 501);
      expect(r['body']['code'], 'not_implemented');
      final p2 = await send(bare, 'POST', '/v1/mission/autopilot/pause');
      expect(p2['status'], 501);
      final r2 = await send(bare, 'POST', '/v1/mission/autopilot/resume');
      expect(r2['status'], 501);
    } finally {
      await bare.stop();
    }
  });
}
