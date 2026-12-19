import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:agent_flutter/ui/smart_home_automation_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAutomationClient extends AgentApiClient {
  _FakeAutomationClient() : super(baseUrl: 'http://127.0.0.1:1', token: 'test');

  var runCalls = 0;
  final _rules = [
    {
      'id': 'rule-1',
      'name': 'Kitchen changed',
      'trigger': 'device_changed',
      'action': 'notify',
      'enabled': true,
      'provider': 'home_assistant',
      'device_id': 'light.kitchen',
      'condition': {'field': 'state', 'equals': 'on'},
      'config': {'channel': 'telegram', 'message': 'Kitchen is {{state}}'},
      'timezone': 'UTC',
    },
  ];

  @override
  Future<Map<String, dynamic>> fetchSmartHomeAutomations() async => {
    'automations': _rules,
  };

  @override
  Future<Map<String, dynamic>> fetchSmartHomeAutomationRuns() async => {
    'runs': [],
  };

  @override
  Future<bool> runSmartHomeAutomation(String id) async {
    runCalls++;
    return true;
  }
}

void main() {
  testWidgets('automation list and manual run are wired', (tester) async {
    final client = _FakeAutomationClient();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmartHomeAutomationPage(
            repo: HttpAgentRepository(client),
            online: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kitchen changed'), findsOneWidget);
    await tester.tap(find.byTooltip('Jalankan'));
    await tester.pumpAndSettle();
    expect(client.runCalls, 1);
  });
}
