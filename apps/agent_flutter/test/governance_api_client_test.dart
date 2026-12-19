import 'dart:convert';
import 'dart:io';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('governance endpoints use the daemon contract', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requests = <Map<String, String>>[];
    final subscription = server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      requests.add({
        'method': request.method,
        'path': request.uri.path,
        'body': body,
      });
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'ok': true, 'initialized': true}));
      await request.response.close();
    });
    final client = AgentApiClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      token: 'test-token',
    );

    try {
      await client.fetchGovernance();
      await client.initializeGovernance();
      await client.createGovernanceIncident({'type': 'prompt_injection'});
      await client.resolveGovernanceIncident('inc-1', {'resolution': 'done'});
      await client.recordGovernanceEvaluation({'score': 95});

      expect(requests.map((request) => request['method']), [
        'GET',
        'POST',
        'POST',
        'POST',
        'POST',
      ]);
      expect(requests.map((request) => request['path']), [
        '/v1/governance',
        '/v1/governance/init',
        '/v1/governance/incidents',
        '/v1/governance/incidents/inc-1/resolve',
        '/v1/governance/evaluations',
      ]);
      expect(jsonDecode(requests[2]['body']!)['type'], 'prompt_injection');
      expect(jsonDecode(requests[3]['body']!)['resolution'], 'done');
      expect(jsonDecode(requests[4]['body']!)['score'], 95);
    } finally {
      client.close();
      await subscription.cancel();
      await server.close(force: true);
    }
  });
}
