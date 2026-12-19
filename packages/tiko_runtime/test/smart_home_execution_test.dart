import 'dart:async';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  test('device execution waits for the shared approval broker', () async {
    final temp = await Directory.systemTemp.createTemp('tiko_smart_execution_');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var executions = 0;
    final subscription = server.listen((request) async {
      if (request.uri.path == '/api/services/light/turn_on') {
        executions++;
      }
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write('{}');
      await request.response.close();
    });
    final config = File('${temp.path}/agent.yaml');
    await config.writeAsString('''
providers:
  chat:
    mock:
      type: mock
''');
    final runtime = await TikoRuntime.create(
      configPath: config.path,
      env: {
        'TIKO_HOME_ASSISTANT_URL': 'http://127.0.0.1:${server.port}',
        'TIKO_HOME_ASSISTANT_TOKEN': 'test-token',
      },
    );
    addTearDown(() async {
      await runtime.close();
      await subscription.cancel();
      await server.close(force: true);
      await temp.delete(recursive: true);
    });

    final pending = runtime.executeSmartHome(
      'home_assistant',
      'light.kitchen',
      {'service': 'light.turn_on', 'entity_id': 'light.kitchen'},
    );
    ApprovalRequest? approval;
    for (var i = 0; i < 50 && approval == null; i++) {
      final requests = await runtime.approvals.all();
      approval = requests.where((item) => item.tool == 'smart_home').lastOrNull;
      if (approval == null) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
    expect(approval, isNotNull);
    expect(executions, 0);

    await runtime.decideApproval(approval!.id, approve: true, actor: 'test');
    final result = await pending;
    expect(result['ok'], isTrue);
    expect(executions, 1);
  });
}
