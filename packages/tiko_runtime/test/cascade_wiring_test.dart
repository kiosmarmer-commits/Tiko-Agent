// GAP-2 (docs/42, docs/66) — wiring host router cascade: config
// `cascade.enabled` + `cascade.cheap/verifier/expensive` (default off),
// `TikoRuntime.runCascade`, command CLI `tiko cascade`, whitelist
// `/v1/config/agent`, status `agentMonitorStatus()` key `cascade`.
//
// Escalation logic inti sudah diuji di agent_core
// (`gap_analysis_42_test.dart`); test ini fokus wiring host: default off,
// parse config, fail-closed config error, dan happy-path mock provider.
import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  group('config cascade (docs/66)', () {
    test('default: off dan id provider kosong', () {
      final (cfg, issues) = TikoConfig.parse('providers:\n  mock: {}\n');
      expect(issues.where((i) => i.fatal), isEmpty);
      expect(cfg.cascadeEnabled, isFalse);
      expect(cfg.cascadeCheap, isEmpty);
      expect(cfg.cascadeVerifier, isEmpty);
      expect(cfg.cascadeExpensive, isEmpty);
    });

    test('opt-in terbaca dari section cascade:', () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  mock: {}
cascade:
  enabled: true
  cheap: mock
  verifier: mock
  expensive: mock
''');
      expect(issues.where((i) => i.fatal), isEmpty);
      expect(cfg.cascadeEnabled, isTrue);
      expect(cfg.cascadeCheap, 'mock');
      expect(cfg.cascadeVerifier, 'mock');
      expect(cfg.cascadeExpensive, 'mock');
    });

    test('whitelist /v1/config/agent memuat 4 path cascade', () {
      const expected = [
        'cascade.enabled',
        'cascade.cheap',
        'cascade.verifier',
        'cascade.expensive',
      ];
      for (final key in expected) {
        expect(
          AgentConfigApi.whitelist.containsKey(key),
          isTrue,
          reason: 'whitelist belum memuat $key',
        );
      }
    });
  });

  group('runCascade wiring (docs/66)', () {
    late Directory temp;
    late TikoRuntime runtime;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('tiko_cascade_');
      final config = File('${temp.path}/agent.yaml');
      await config.writeAsString('''
providers:
  chat:
    mock:
      type: mock
      scenario: plain
''');
      runtime = await TikoRuntime.create(configPath: config.path);
    });

    tearDown(() async {
      await runtime.events.close();
      await temp.delete(recursive: true);
    });

    test('fail-closed: cascade nonaktif → StateError jelas', () async {
      await expectLater(
        runtime.runCascade('halo'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('cascade.enabled'),
          ),
        ),
      );
    });

    test('fail-closed: cheap provider tidak dikenal → StateError', () async {
      final cfgPath = '${temp.path}/agent2.yaml';
      await File(cfgPath).writeAsString('''
providers:
  chat:
    mock:
      type: mock
      scenario: plain
cascade:
  enabled: true
  cheap: tidak-ada
''');
      final rt2 = await TikoRuntime.create(configPath: cfgPath);
      try {
        await expectLater(
          rt2.runCascade('halo'),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('cascade.cheap'),
            ),
          ),
        );
      } finally {
        await rt2.events.close();
      }
    });

    test('happy path mock (tanpa verifier): attempts 1, tidak eskalasi',
        () async {
      final cfgPath = '${temp.path}/agent3.yaml';
      await File(cfgPath).writeAsString('''
providers:
  chat:
    mock:
      type: mock
      scenario: plain
cascade:
  enabled: true
  cheap: mock
''');
      final rt3 = await TikoRuntime.create(configPath: cfgPath);
      try {
        final outcome = await rt3.runCascade('halo');
        expect(outcome.escalated, isFalse);
        expect(outcome.attempts, 1);
        expect(outcome.providerChain, ['mock']);
        expect(outcome.answer, isNotEmpty);
        expect(outcome.verifierVerdict, isNull);
      } finally {
        await rt3.events.close();
      }
    });
  });
}
