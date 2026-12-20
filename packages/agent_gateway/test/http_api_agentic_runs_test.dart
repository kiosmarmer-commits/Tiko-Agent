import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

void main() {
  late HttpApiServer server;
  late HttpApiServer bare;

  setUp(() async {
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'test-only',
      port: 0,
      agentRunsProvider: () async => {
        'runs': [
          {'id': 'run-1', 'kind': 'chat', 'status': 'completed'},
        ],
        'active': <Map<String, dynamic>>[],
        'recent': [
          {'id': 'run-1', 'kind': 'chat', 'status': 'completed'},
        ],
        'guardrails': <Map<String, dynamic>>[],
        'evaluations': <Map<String, dynamic>>[],
      },
      agentRunGetter: (id) async => id == 'run-1'
          ? {'id': id, 'kind': 'chat', 'status': 'completed'}
          : null,
      agentRunResume: (id) async => {'ok': true, 'run_id': id},
      agentRunReplay: (id) async => {'ok': true, 'run_id': id, 'replay_of': id},
    );
    await server.start();
    bare = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'test-only',
      port: 0,
    );
    await bare.start();
  });

  tearDown(() async {
    await server.stop();
    await bare.stop();
  });

  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    HttpApiServer? target,
    bool auth = true,
  }) async {
    final client = HttpClient();
    try {
      final request = await client.openUrl(
        method,
        Uri.parse('http://127.0.0.1:${(target ?? server).boundPort}$path'),
      );
      if (auth) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer test-only',
        );
      }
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

  test(
    'agentic run endpoints expose snapshot, detail, resume, and replay',
    () async {
      final list = await send('GET', '/v1/agentic/runs');
      expect(list['status'], 200);
      expect((list['body']['runs'] as List).single['id'], 'run-1');

      final detail = await send('GET', '/v1/agentic/runs/run-1');
      expect(detail['status'], 200);
      expect(detail['body']['kind'], 'chat');
      expect((await send('GET', '/v1/agentic/runs/missing'))['status'], 404);

      final resumed = await send('POST', '/v1/agentic/runs/run-1/resume');
      expect(resumed['status'], 200);
      expect(resumed['body']['run_id'], 'run-1');
      final replayed = await send('POST', '/v1/agentic/runs/run-1/replay');
      expect(replayed['status'], 200);
      expect(replayed['body']['replay_of'], 'run-1');
    },
  );

  test('bare daemon returns 501 and missing auth returns 401', () async {
    expect(
      (await send('GET', '/v1/agentic/runs', target: bare))['status'],
      501,
    );
    expect((await send('GET', '/v1/agentic/runs', auth: false))['status'], 401);
  });
}
