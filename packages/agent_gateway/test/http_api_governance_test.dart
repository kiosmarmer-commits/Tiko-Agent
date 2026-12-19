import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

void main() {
  late HttpApiServer server;
  late HttpClient client;
  var initializeCalls = 0;
  var incidentBodies = <Map<String, dynamic>>[];
  var evaluationBodies = <Map<String, dynamic>>[];
  var resolveCalls = <Map<String, dynamic>>[];
  var throwArgument = false;
  var throwState = false;

  setUp(() async {
    initializeCalls = 0;
    incidentBodies = <Map<String, dynamic>>[];
    evaluationBodies = <Map<String, dynamic>>[];
    resolveCalls = <Map<String, dynamic>>[];
    throwArgument = false;
    throwState = false;
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'governance-token',
      apiKeys: parseApiKeysSpec(
        'viewer-key:viewer;operator-key:operator;admin-key:admin',
      ),
      port: 0,
      governanceProvider: () async => <String, dynamic>{
        'status': 'draft',
        'summary': <String, dynamic>{'open_incidents': 0},
      },
      governanceInitialize: () async {
        initializeCalls += 1;
        return <String, dynamic>{'initialized': true};
      },
      governanceIncidentStarter: (body) async {
        if (throwArgument) throw ArgumentError('invalid incident');
        incidentBodies.add(body);
        return <String, dynamic>{
          'incident': <String, dynamic>{'id': 'inc-1', 'status': 'open'},
          'estop_engaged': true,
        };
      },
      governanceIncidentResolver: (id, body) async {
        if (throwState) throw StateError('incident tidak ditemukan');
        resolveCalls.add(<String, dynamic>{'id': id, 'body': body});
        return <String, dynamic>{
          'incident': <String, dynamic>{'id': id, 'status': 'resolved'},
          'estop_engaged': true,
        };
      },
      governanceEvaluationStarter: (body) async {
        evaluationBodies.add(body);
        return <String, dynamic>{'id': 'eval-1', 'status': body['status']};
      },
    );
    await server.start();
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.stop();
  });

  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    Object? body,
    String? token = 'governance-token',
    String? rawBody,
  }) async {
    final request = await client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:${server.boundPort}$path'),
    );
    if (token != null) request.headers.set('Authorization', 'Bearer $token');
    request.headers.contentType = ContentType.json;
    if (rawBody != null) {
      request.add(utf8.encode(rawBody));
    } else if (body != null) {
      request.add(utf8.encode(jsonEncode(body)));
    }
    final response = await request.close();
    final text = await utf8.decoder.bind(response).join();
    return <String, dynamic>{
      'status': response.statusCode,
      'body': text.isEmpty ? null : jsonDecode(text),
    };
  }

  test('GOV-API-1: 501 fail-closed tanpa callback governance', () async {
    final bare = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'governance-token',
      port: 0,
    );
    await bare.start();
    final bareClient = HttpClient();
    try {
      final request = await bareClient.getUrl(
        Uri.parse('http://127.0.0.1:${bare.boundPort}/v1/governance'),
      );
      request.headers.set('Authorization', 'Bearer governance-token');
      final response = await request.close();
      expect(response.statusCode, 501);
      final body = jsonDecode(await utf8.decoder.bind(response).join());
      expect(body['code'], 'not_implemented');
    } finally {
      bareClient.close(force: true);
      await bare.stop();
    }
  });

  test(
    'GOV-API-2: snapshot, init, incident, resolve, dan evaluation',
    () async {
      final snapshot = await send('GET', '/v1/governance');
      expect(snapshot['status'], 200);
      expect(snapshot['body']['status'], 'draft');

      final initialized = await send('POST', '/v1/governance/init');
      expect(initialized['status'], 200);
      expect(initialized['body']['initialized'], isTrue);
      expect(initializeCalls, 1);

      final created = await send(
        'POST',
        '/v1/governance/incidents',
        body: {
          'type': 'prompt_injection',
          'severity': 'high',
          'summary': 'test incident',
          'actor': 'api-test',
        },
      );
      expect(created['status'], 200);
      expect(created['body']['ok'], isTrue);
      expect(created['body']['estop_engaged'], isTrue);
      expect(incidentBodies.single['type'], 'prompt_injection');

      final resolved = await send(
        'POST',
        '/v1/governance/incidents/inc-1/resolve',
        body: <String, dynamic>{'actor': 'api-test', 'resolution': 'mitigated'},
      );
      expect(resolved['status'], 200);
      expect(resolved['body']['incident']['status'], 'resolved');
      expect(resolveCalls.single['id'], 'inc-1');

      final evaluation = await send(
        'POST',
        '/v1/governance/evaluations',
        body: <String, dynamic>{
          'suite': 'security',
          'status': 'pass',
          'score': 100,
          'actor': 'ci',
        },
      );
      expect(evaluation['status'], 200);
      expect(evaluation['body']['status'], 'pass');
      expect(evaluationBodies.single['score'], 100);
    },
  );

  test('GOV-API-3: error domain dan JSON invalid dipetakan', () async {
    throwArgument = true;
    final invalid = await send('POST', '/v1/governance/incidents', body: {});
    expect(invalid['status'], 400);
    expect(invalid['body']['code'], 'invalid_request');

    throwArgument = false;
    throwState = true;
    final conflict = await send(
      'POST',
      '/v1/governance/incidents/inc-1/resolve',
      body: <String, dynamic>{'resolution': 'test'},
    );
    expect(conflict['status'], 409);
    expect(conflict['body']['code'], 'conflict');

    throwState = false;
    final malformed = await send(
      'POST',
      '/v1/governance/evaluations',
      rawBody: '{bad json',
    );
    expect(malformed['status'], 400);
    expect(malformed['body']['code'], 'invalid_request');
  });

  test('GOV-API-4: viewer read-only, operator incident, admin init', () async {
    final viewerGet = await send('GET', '/v1/governance', token: 'viewer-key');
    expect(viewerGet['status'], 200);

    final viewerPost = await send(
      'POST',
      '/v1/governance/incidents',
      token: 'viewer-key',
      body: <String, dynamic>{},
    );
    expect(viewerPost['status'], 403);

    final operatorInit = await send(
      'POST',
      '/v1/governance/init',
      token: 'operator-key',
    );
    expect(operatorInit['status'], 403);

    final adminInit = await send(
      'POST',
      '/v1/governance/init',
      token: 'admin-key',
    );
    expect(adminInit['status'], 200);

    final operatorIncident = await send(
      'POST',
      '/v1/governance/incidents',
      token: 'operator-key',
      body: <String, dynamic>{'type': 'test'},
    );
    expect(operatorIncident['status'], 200);

    final operatorEvaluation = await send(
      'POST',
      '/v1/governance/evaluations',
      token: 'operator-key',
      body: <String, dynamic>{'suite': 'security', 'status': 'pass'},
    );
    expect(operatorEvaluation['status'], 200);
  });
}
