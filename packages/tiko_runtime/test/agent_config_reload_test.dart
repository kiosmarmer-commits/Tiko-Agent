import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  late Directory temp;
  late String configPath;
  late TikoRuntime rt;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko-agent-reload-');
    await Directory('${temp.path}/skills').create(recursive: true);
    configPath = '${temp.path}/agent.yaml';
    await File(configPath).writeAsString('''
profile: default
workspace: "."
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
agent:
  deliberation: true
adversarial_twin:
  enabled: false
''');
    rt = await TikoRuntime.create(configPath: configPath);
  });

  tearDown(() async {
    await rt.close();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  Future<void> rewriteConfig(String extra) async {
    await File(configPath).writeAsString('''
profile: default
workspace: "."
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
agent:
  deliberation: true
adversarial_twin:
  enabled: true
  max_calls_per_day: 7
$extra
''');
  }

  test('subset aman di-reload live — config runtime terganti tanpa restart',
      () async {
    await rewriteConfig('');
    final r = await rt.reloadAgentConfigFlags([
      'adversarial_twin.enabled',
      'adversarial_twin.max_calls_per_day',
      'agent.deliberation',
    ]);
    expect(r['applied'], 'live');
    expect(r['reloaded'], [
      'adversarial_twin.enabled',
      'adversarial_twin.max_calls_per_day',
      'agent.deliberation',
    ]..sort());
    expect(rt.config.adversarialTwin.enabled, isTrue);
    expect(rt.config.adversarialTwin.maxCallsPerDay, 7);
    expect(rt.config.agentDeliberation, isTrue);
  });

  test('cache engine twin di-reset — engine baru memakai config terbaru',
      () async {
    await rewriteConfig('');
    await rt.reloadAgentConfigFlags(['adversarial_twin.enabled']);
    final before = rt.adversarialTwinFor(rt.auxiliaryLlm());
    expect(before, isNotNull);
    expect(before!.config.maxCallsPerDay, 7);

    await File(configPath).writeAsString('''
profile: default
workspace: "."
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
adversarial_twin:
  enabled: true
  max_calls_per_day: 9
''');
    final r = await rt
        .reloadAgentConfigFlags(['adversarial_twin.max_calls_per_day']);
    expect(r['applied'], 'live');
    final after = rt.adversarialTwinFor(rt.auxiliaryLlm());
    expect(after, isNot(same(before)));
    expect(after!.config.maxCallsPerDay, 9);
  });

  test('twin dimatikan via reload — adversarialTwinFor langsung null',
      () async {
    await File(configPath).writeAsString('''
profile: default
workspace: "."
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
adversarial_twin:
  enabled: false
''');
    final r = await rt.reloadAgentConfigFlags(['adversarial_twin.enabled']);
    expect(r['applied'], 'live');
    expect(rt.adversarialTwinFor(rt.auxiliaryLlm()), isNull);
  });

  test('path di luar subset -> pending_restart, config lama utuh',
      () async {
    await rewriteConfig('');
    final r = await rt.reloadAgentConfigFlags(['deep_solve.enabled']);
    expect(r['applied'], 'pending_restart');
    expect(r['reloaded'], isEmpty);
    expect(rt.config.adversarialTwin.enabled, isFalse);
  });

  test('campuran aman + tidak aman -> pending_restart (all-or-nothing)',
      () async {
    await rewriteConfig('');
    final r = await rt.reloadAgentConfigFlags([
      'agent.deliberation',
      'group_chat.enabled',
    ]);
    expect(r['applied'], 'pending_restart');
    expect(rt.config.adversarialTwin.enabled, isFalse);
    expect(rt.config.agentDeliberation, isTrue);
  });

  test('paths kosong -> pending_restart tanpa mutasi', () async {
    final r = await rt.reloadAgentConfigFlags(const <String>[]);
    expect(r['applied'], 'pending_restart');
  });

  test('agentMonitorStatus — telemetri twin + sinyal deliberasi', () async {
    final before = rt.agentMonitorStatus();
    expect(before['deliberation'], {'enabled': true});
    final twin0 = before['adversarial_twin'] as Map;
    expect(twin0['enabled'], isFalse);
    expect(twin0['calls_today'], 0);
    expect(twin0['max_calls_per_day'],
        rt.config.adversarialTwin.maxCallsPerDay);

    await rewriteConfig('');
    await rt.reloadAgentConfigFlags(['adversarial_twin.enabled']);
    rt.adversarialTwinFor(rt.auxiliaryLlm());
    final twin1 =
        (rt.agentMonitorStatus()['adversarial_twin'] as Map);
    expect(twin1['enabled'], isTrue);
    expect(twin1['calls_today'], 0);
    expect(twin1['max_calls_per_day'], 7);
  });
}
