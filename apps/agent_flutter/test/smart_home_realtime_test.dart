import 'dart:async';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:agent_flutter/ui/smart_home_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeRealtimeClient extends AgentApiClient {
  _FakeRealtimeClient() : super(baseUrl: 'http://127.0.0.1:1', token: 'test');

  final _events = StreamController<Map<String, dynamic>>.broadcast();

  @override
  Stream<Map<String, dynamic>> streamEvents() => _events.stream;

  @override
  Future<Map<String, dynamic>> fetchSmartHomeProviders() async => {
    'providers': ['home_assistant'],
  };

  @override
  Future<Map<String, dynamic>> fetchSmartHomeDevices({
    String? provider,
  }) async => {
    'devices': [
      {
        'id': 'light.kitchen',
        'name': 'Kitchen light',
        'provider': 'home_assistant',
        'category': 'light',
        'online': true,
        'capabilities': ['on_off'],
        'state': {'state': 'off'},
      },
    ],
  };

  void emitState(String state) => _events.add({
    'type': 'smart_home.device_changed',
    'provider': 'home_assistant',
    'device_id': 'light.kitchen',
    'state': {'state': state},
    'online': true,
  });
}

void main() {
  testWidgets('device event updates card without manual refresh', (
    tester,
  ) async {
    final client = _FakeRealtimeClient();
    addTearDown(client._events.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmartHomePage(
            repo: HttpAgentRepository(client),
            online: true,
            eventSource: client.streamEvents,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('state=off'), findsOneWidget);

    client.emitState('on');
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('state=on'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
