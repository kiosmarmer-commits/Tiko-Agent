import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

Map<String, dynamic> _rule({
  String id = 'rule-1',
  String trigger = 'device_changed',
  String action = 'notify',
  String cron = '',
}) => {
  'id': id,
  'name': 'Kitchen changed',
  'trigger': trigger,
  'action': action,
  'provider': 'home_assistant',
  'device_id': 'light.kitchen',
  'condition': {'field': 'state', 'equals': 'on'},
  'config': {
    'channel': 'telegram',
    'session_key': 'tg:1',
    'message': '{{device_id}} is {{state}}',
  },
  if (trigger == 'schedule') ...{
    'condition': {},
    'cron': cron,
    'timezone': 'UTC',
  },
  'created_at': '2026-01-01T00:00:00.000Z',
  'updated_at': '2026-01-01T00:00:00.000Z',
};

Future<void> _waitUntil(bool Function() condition) async {
  for (var i = 0; i < 50; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  fail('condition not reached');
}

void main() {
  late Directory temp;
  late EventBus events;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('tiko_smart_automation_');
    events = EventBus();
  });

  tearDown(() async {
    await events.close();
    temp.deleteSync(recursive: true);
  });

  test('rule validation rejects missing device command', () {
    final rule = SmartHomeAutomationRule.fromJson({
      ..._rule(action: 'device_command'),
      'config': {},
    });
    expect(() => rule.validate(), throwsFormatException);
  });

  test('event trigger executes matching action and persists rule', () async {
    final calls = <Map<String, dynamic>>[];
    final store = SmartHomeAutomationStore(
      persistPath: '${temp.path}/automations.json',
    );
    final engine = SmartHomeAutomationEngine(
      events: events,
      store: store,
      onAction: (rule, event) async {
        calls.add({
          'rule': rule.id,
          'message': renderSmartHomeAutomationTemplate(
            rule.config['message'] as String,
            rule,
            event,
          ),
        });
      },
    );
    addTearDown(engine.close);
    await engine.start();
    await engine.add(_rule());

    events.emit('smart_home.device_changed', {
      'provider': 'home_assistant',
      'device_id': 'light.kitchen',
      'state': {'state': 'off'},
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(calls, isEmpty);

    events.emit('smart_home.device_changed', {
      'provider': 'home_assistant',
      'device_id': 'light.kitchen',
      'state': {'state': 'on'},
    });
    await _waitUntil(() => calls.length == 1);
    expect(calls.single['message'], 'light.kitchen is on');

    final restored = SmartHomeAutomationStore(
      persistPath: '${temp.path}/automations.json',
    );
    await restored.load();
    expect(restored.all.single.id, 'rule-1');
  });

  test('cron trigger runs with injected clock', () async {
    var now = DateTime.utc(2026, 1, 1, 0, 0);
    final calls = <String>[];
    final engine = SmartHomeAutomationEngine(
      events: events,
      store: SmartHomeAutomationStore(persistPath: '${temp.path}/cron.json'),
      tickInterval: const Duration(days: 1),
      clock: () => now,
      onAction: (rule, event) async {
        calls.add(rule.id);
      },
    );
    addTearDown(engine.close);
    await engine.start();
    await engine.add(
      _rule(id: 'cron-1', trigger: 'schedule', cron: '* * * * *'),
    );

    now = now.add(const Duration(minutes: 1));
    await engine.tick();
    expect(calls, ['cron-1']);
  });

  test('manual run returns false for unknown rule', () async {
    final engine = SmartHomeAutomationEngine(
      events: events,
      store: SmartHomeAutomationStore(),
      onAction: (rule, event) async {},
    );
    addTearDown(engine.close);
    await engine.start();
    expect(await engine.run('missing'), isFalse);
  });
}
