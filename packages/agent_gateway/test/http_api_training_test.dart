import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// Pipeline training AI lokal (T0–T5, docs/21) via HTTP: GET /v1/training,
/// POST /v1/training/consent|build|induce|unlearn di atas callbacks wiring;
/// 501 fail-closed bila callback null; 400 untuk payload tidak valid.
void main() {
  late HttpApiServer server;
  late HttpClient client;
  var statusCalls = 0;
  var consentCalls = <Map<String, String>>[];
  var buildBodies = <Map<String, dynamic>>[];
  var induceBodies = <Map<String, dynamic>>[];
  var unlearnBodies = <Map<String, dynamic>>[];
  var throwArgumentError = false;

  setUp(() async {
    statusCalls = 0;
    consentCalls = [];
    buildBodies = [];
    induceBodies = [];
    unlearnBodies = [];
    throwArgumentError = false;
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'training-token-0123456789abcdef',
      port: 0,
      trainingStatusProvider: () async {
        statusCalls++;
        return {
          'config': {'enabled': true, 'min_quality': 55, 'format': 'messages'},
          'scopes': {'chat': true, 'memory': false, 'files': false},
          'audit': const <Map<String, dynamic>>[],
        };
      },
      trainingConsentSetter: (action, scope, actor) async {
        consentCalls.add({'action': action, 'scope': scope, 'actor': actor});
        return {'scopes': {scope: action == 'grant'}};
      },
      trainingBuildStarter: (body) async {
        if (throwArgumentError) throw ArgumentError('consent belum diberikan');
        buildBodies.add(body);
        return {'out': body['out'], 'counts': {'written': 3}};
      },
      trainingInduceStarter: (body) async {
        if (throwArgumentError) throw ArgumentError('consent belum diberikan');
        induceBodies.add(body);
        return {
          'candidates': [
            {'id': 'wf-abc123', 'sequence': ['a', 'b']},
          ],
          'skill_drafts_written': 1,
        };
      },
      trainingUnlearnHandler: (body) async {
        if (throwArgumentError) throw ArgumentError('scope tidak dikenal');
        unlearnBodies.add(body);
        return {'action': 'dataset_deleted', 'files_deleted': 2};
      },
    );
    await server.start();
    client = HttpClient();
  });

  tearDown(() async {
    client.close();
    await server.stop();
  });

  Future<Map<String, dynamic>> get(String path) async {
    final req = await client.getUrl(
      Uri.parse('http://127.0.0.1:${server.boundPort}$path'),
    );
    req.headers.set('Authorization', 'Bearer training-token-0123456789abcdef');
    final res = await req.close();
    return {
      'status': res.statusCode,
      'body': jsonDecode(await res.transform(utf8.decoder).join()),
    };
  }

  Future<Map<String, dynamic>> post(String path, Object? body) async {
    final req = await client.postUrl(
      Uri.parse('http://127.0.0.1:${server.boundPort}$path'),
    );
    req.headers.set('Authorization', 'Bearer training-token-0123456789abcdef');
    req.headers.contentType = ContentType.json;
    if (body != null) req.add(utf8.encode(jsonEncode(body)));
    final res = await req.close();
    return {
      'status': res.statusCode,
      'body': jsonDecode(await res.transform(utf8.decoder).join()),
    };
  }

  test('TRAIN-API-1: 501 fail-closed tanpa callback training', () async {
    final bare = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'training-token-0123456789abcdef',
      port: 0,
    );
    await bare.start();
    try {
      final c = HttpClient();
      final req = await c.getUrl(
        Uri.parse('http://127.0.0.1:${bare.boundPort}/v1/training'),
      );
      req.headers.set('Authorization', 'Bearer training-token-0123456789abcdef');
      final res = await req.close();
      expect(res.statusCode, 501);
      final body = jsonDecode(await res.transform(utf8.decoder).join())
          as Map<String, dynamic>;
      expect(body['code'], 'not_implemented');
      c.close();
    } finally {
      await bare.stop();
    }
  });

  test('TRAIN-API-2: status, consent grant/revoke, validasi payload', () async {
    final status = await get('/v1/training');
    expect(status['status'], 200);
    expect((status['body']['config'] as Map)['enabled'], isTrue);
    expect(statusCalls, 1);

    final grant = await post('/v1/training/consent', {
      'action': 'grant',
      'scope': 'chat',
      'actor': 'gui-user',
    });
    expect(grant['status'], 200);
    expect(grant['body']['ok'], isTrue);
    expect(consentCalls.single, {
      'action': 'grant',
      'scope': 'chat',
      'actor': 'gui-user',
    });

    final badAction = await post('/v1/training/consent', {
      'action': 'delete',
      'scope': 'chat',
    });
    expect(badAction['status'], 400);
    final badScope = await post('/v1/training/consent', {
      'action': 'grant',
      'scope': '',
    });
    expect(badScope['status'], 400);
  });

  test('TRAIN-API-3: build, induce, unlearn — valid + ArgumentError → 400', () async {
    final build = await post('/v1/training/build', {
      'out': '/tmp/ds.jsonl',
      'format': 'dpo',
      'min_quality': 60,
      'sensitive': true,
    });
    expect(build['status'], 200);
    expect(buildBodies.single['format'], 'dpo');
    expect(buildBodies.single['sensitive'], isTrue);

    final induce = await post('/v1/training/induce', {
      'out': '/tmp/wf.jsonl',
      'min_occurrences': 2,
    });
    expect(induce['status'], 200);
    expect((induce['body']['candidates'] as List), hasLength(1));
    expect(induceBodies.single['min_occurrences'], 2);

    final unlearn = await post('/v1/training/unlearn', {
      'scope': 'chat',
      'dataset': '/tmp/ds.jsonl',
    });
    expect(unlearn['status'], 200);
    expect(unlearn['body']['action'], 'dataset_deleted');

    throwArgumentError = true;
    final rejectedBuild = await post('/v1/training/build', {
      'out': '/tmp/ds2.jsonl',
    });
    expect(rejectedBuild['status'], 400);
    expect(rejectedBuild['body']['code'], 'invalid_request');
    final rejectedUnlearn = await post('/v1/training/unlearn', {
      'scope': 'chat',
      'dataset': '/tmp/x.jsonl',
    });
    expect(rejectedUnlearn['status'], 400);

    final missingOut = await post('/v1/training/build', const {});
    expect(missingOut['status'], 400);
  });
}
