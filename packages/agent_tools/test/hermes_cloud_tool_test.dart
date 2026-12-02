import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  final ctx = ToolContext(
    session: Session(id: 's', channel: 'cli', userKey: 'u'),
    workspacePath: '.',
  );

  Map<String, dynamic> jsonOf(ToolResult r) =>
      jsonDecode(r.content) as Map<String, dynamic>;

  test('fail-closed tanpa konfigurasi (tanpa default)', () async {
    final tool = HermesCloudTool(
      baseUrl: '',
      token: '',
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );
    for (final action in ['status', 'deploy', 'logs']) {
      final r = await tool.run({'action': action, 'deployment_id': 'd1', 'ref': 'main'}, ctx);
      expect(r.isError, isTrue, reason: 'action $action harus fail-closed');
      expect(jsonOf(r)['error'], contains('fail-closed'));
    }
  });

  test('status: GET {base}/v1/deployments/{id}', () async {
    final requests = <http.Request>[];
    final tool = HermesCloudTool(
      baseUrl: 'https://hermes.cloud.test',
      token: 'tkn',
      httpClient: MockClient((req) async {
        requests.add(req);
        return http.Response(
            jsonEncode({'id': 'd1', 'state': 'live'}), 200);
      }),
    );
    final r = await tool.run({'action': 'status', 'deployment_id': 'd1'}, ctx);
    expect(r.isError, isFalse);
    expect(requests.single.method, 'GET');
    expect(requests.single.url.toString(),
        'https://hermes.cloud.test/v1/deployments/d1');
    expect(requests.single.headers['Authorization'], 'Bearer tkn');
    final out = jsonOf(r);
    expect((out['response'] as Map)['state'], 'live');
  });

  test('deploy: POST {base}/v1/deployments dengan ref', () async {
    final requests = <http.Request>[];
    final tool = HermesCloudTool(
      baseUrl: 'https://hermes.cloud.test',
      token: 'tkn',
      httpClient: MockClient((req) async {
        requests.add(req);
        return http.Response(
            jsonEncode({'id': 'd2', 'state': 'building'}), 201);
      }),
    );
    final r = await tool.run({'action': 'deploy', 'ref': 'v1.2.3'}, ctx);
    expect(r.isError, isFalse);
    expect(requests.single.method, 'POST');
    expect(requests.single.url.toString(),
        'https://hermes.cloud.test/v1/deployments');
    final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
    expect(body['ref'], 'v1.2.3');
    expect(body.containsKey('image'), isFalse);
  });

  test('deploy tanpa ref = error', () async {
    final tool = HermesCloudTool(
      baseUrl: 'https://hermes.cloud.test',
      token: 'tkn',
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );
    final r = await tool.run({'action': 'deploy'}, ctx);
    expect(r.isError, isTrue);
  });

  test('logs: GET {base}/v1/deployments/{id}/logs', () async {
    final requests = <http.Request>[];
    final tool = HermesCloudTool(
      baseUrl: 'https://hermes.cloud.test',
      token: 'tkn',
      httpClient: MockClient((req) async {
        requests.add(req);
        return http.Response(jsonEncode({'lines': ['a', 'b']}), 200);
      }),
    );
    final r = await tool.run({'action': 'logs', 'deployment_id': 'd1'}, ctx);
    expect(r.isError, isFalse);
    expect(requests.single.url.toString(),
        'https://hermes.cloud.test/v1/deployments/d1/logs');
  });

  test('HTTP 401 fail-closed dengan pesan auth', () async {
    final tool = HermesCloudTool(
      baseUrl: 'https://hermes.cloud.test',
      token: 'bad',
      httpClient: MockClient((_) async => http.Response('{}', 401)),
    );
    final r = await tool.run({'action': 'status', 'deployment_id': 'd1'}, ctx);
    expect(r.isError, isTrue);
    expect(jsonOf(r)['error'], contains('auth ditolak'));
  });

  test('action tak dikenal = error', () async {
    final tool = HermesCloudTool(
      baseUrl: 'https://hermes.cloud.test',
      token: 'tkn',
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );
    final r = await tool.run({'action': 'destroy'}, ctx);
    expect(r.isError, isTrue);
  });
}
