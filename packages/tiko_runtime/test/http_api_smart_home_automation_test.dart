import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  test('smart-home automation REST supports CRUD and manual run', () async {
    final temp = await Directory.systemTemp.createTemp(
      'tiko_ha_automation_api_',
    );
    final events = EventBus();
    final runs = <String>[];
    final engine = SmartHomeAutomationEngine(
      events: events,
      store: SmartHomeAutomationStore(
        persistPath: '${temp.path}/automations.json',
      ),
      onAction: (rule, event) async {
        runs.add(rule.id);
      },
    );
    await engine.start();
    final server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'automation-token-0123456789abcdef',
      port: 0,
      smartHomeAutomations: () async => engine.snapshot(),
      createSmartHomeAutomation: engine.add,
      updateSmartHomeAutomation: engine.update,
      deleteSmartHomeAutomation: engine.remove,
      runSmartHomeAutomation: engine.run,
      smartHomeAutomationRuns: () async => engine.runs,
    );
    await server.start();
    addTearDown(() async {
      await server.stop();
      await engine.close();
      await events.close();
      await temp.delete(recursive: true);
    });

    Future<Map<String, dynamic>> send(
      String method,
      String path, {
      Object? body,
      String? rawBody,
      bool auth = true,
    }) async {
      final client = HttpClient();
      try {
        final request = await client.openUrl(
          method,
          Uri.parse('http://127.0.0.1:${server.boundPort}$path'),
        );
        if (auth) {
          request.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer automation-token-0123456789abcdef',
          );
        }
        if (rawBody != null || body != null) {
          request.headers.contentType = ContentType.json;
          request.write(rawBody ?? jsonEncode(body));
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

    expect(
      (await send('GET', '/v1/smart-home/automations', auth: false))['status'],
      401,
    );
    expect(
      (await send('GET', '/v1/smart-home/automations'))['body']['automations'],
      isEmpty,
    );
    expect(
      (await send(
        'POST',
        '/v1/smart-home/automations',
        rawBody: '{',
      ))['status'],
      400,
    );

    final created = await send(
      'POST',
      '/v1/smart-home/automations',
      body: {
        'name': 'Notify kitchen',
        'trigger': 'device_changed',
        'action': 'notify',
        'provider': 'home_assistant',
        'device_id': 'light.kitchen',
        'condition': {'field': 'state', 'equals': 'on'},
        'config': {'channel': 'telegram', 'message': 'Kitchen is {{state}}'},
      },
    );
    expect(created['status'], 201);
    final id = created['body']['id'] as String;

    expect(
      (await send(
        'PATCH',
        '/v1/smart-home/automations/$id',
        rawBody: '{',
      ))['status'],
      400,
    );

    final updated = await send(
      'PATCH',
      '/v1/smart-home/automations/$id',
      body: {'enabled': false},
    );
    expect(updated['status'], 200);
    expect(updated['body']['enabled'], isFalse);

    final ran = await send('POST', '/v1/smart-home/automations/$id/run');
    expect(ran['status'], 200);
    expect(runs, [id]);
    expect(
      (await send('GET', '/v1/smart-home/automations/runs'))['body']['runs'],
      isNotEmpty,
    );

    expect(
      (await send('DELETE', '/v1/smart-home/automations/$id'))['status'],
      200,
    );
    expect(
      (await send('GET', '/v1/smart-home/automations'))['body']['automations'],
      isEmpty,
    );
  });
}
