// docs/67 — wiring host routing lanjutan: knob config `routing.weighted_
// loadbalance` (default off), `routing.rules` (default kosong), dan
// `agent.retry_status_codes` (default kosong); whitelist config API dan
// snapshot status `agentMonitorStatus()` key `routing`.
import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  group('config routing (docs/67)', () {
    test('default: semua knob off/kosong', () {
      final (cfg, issues) = TikoConfig.parse('providers:\n  mock: {}\n');
      expect(issues.where((i) => i.fatal), isEmpty);
      expect(cfg.routingWeightedLoadbalance, isFalse);
      expect(cfg.routingRules, isEmpty);
      expect(cfg.agentRetryStatusCodes, isEmpty);
    });

    test('opt-in terbaca: weighted_loadbalance + rules + retry_status_codes',
        () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  chat:
    mock:
      type: mock
      weight: 9
routing:
  weighted_loadbalance: true
  rules:
    - id: cek-status
      provider: mock
      contains:
        - cek status
    - id: panjang
      provider: mock
      min_len: 200
agent:
  retry_status_codes:
    - 503
    - 529
''');
      expect(issues.where((i) => i.fatal), isEmpty);
      expect(cfg.routingWeightedLoadbalance, isTrue);
      expect(cfg.routingRules.length, 2);
      expect(cfg.routingRules.first['id'], 'cek-status');
      expect(cfg.routingRules.first['provider'], 'mock');
      expect(cfg.routingRules[1]['min_len'], 200);
      expect(cfg.agentRetryStatusCodes, [503, 529]);
    });

    test('rule invalid dibuang non-fatal (fail-open)', () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  mock: {}
routing:
  rules:
    - provider: ""
    - contains:
        - tanpa provider
''');
      expect(issues.where((i) => i.fatal), isEmpty);
      expect(cfg.routingRules, isEmpty);
      expect(issues, isNotEmpty);
    });

    test('status code invalid dibuang non-fatal', () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  mock: {}
agent:
  retry_status_codes:
    - 99
    - abc
    - 503
''');
      expect(issues.where((i) => i.fatal), isEmpty);
      expect(cfg.agentRetryStatusCodes, [503]);
    });

    test('whitelist /v1/config/agent memuat path routing baru', () {
      expect(
        AgentConfigApi.whitelist.containsKey('routing.weighted_loadbalance'),
        isTrue,
      );
      expect(
        AgentConfigApi.whitelist.containsKey('agent.retry_status_codes'),
        isTrue,
      );
    });
  });

  group('status routing (docs/67)', () {
    late Directory temp;
    late TikoRuntime runtime;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('tiko_routing_');
      final config = File('${temp.path}/agent.yaml');
      await config.writeAsString('''
providers:
  chat:
    mock:
      type: mock
      scenario: plain
routing:
  weighted_loadbalance: true
  rules:
    - id: pin-mock
      provider: mock
      contains:
        - ringan
''');
      runtime = await TikoRuntime.create(configPath: config.path);
    });

    tearDown(() async {
      await runtime.events.close();
      await temp.delete(recursive: true);
    });

    test('snapshot agentMonitorStatus memuat key routing', () {
      final status = runtime.agentMonitorStatus();
      final routing = status['routing'] as Map<dynamic, dynamic>;
      expect(routing['weighted_loadbalance'], isTrue);
      expect(routing['conditional_rules'], 1);
      expect(routing['conditional_matches'], 0);
      expect(routing['weighted_picks'], isA<Map<dynamic, dynamic>>());
    });
  });
}
