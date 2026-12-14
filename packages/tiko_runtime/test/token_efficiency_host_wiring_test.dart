// Wiring host token-efficiency (docs/64): GAP-1/1b/3/4 (docs/42) —
// config `agent.stabilize_prefix`, `agent.tool_result_cache`,
// `agent.tool_result_cache_allowlist`, `agent.adaptive_effort`,
// `agent.cache_accounting` — semua default OFF (additive, fail-closed).
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  group('config token-efficiency host (docs/64)', () {
    test('default: semua knob OFF dan allowlist kosong', () {
      final (cfg, issues) = TikoConfig.parse('providers:\n  mock: {}\n');
      expect(issues.where((i) => i.fatal), isEmpty);
      expect(cfg.agentStabilizePrefix, isFalse);
      expect(cfg.agentToolResultCache, isFalse);
      expect(cfg.agentToolResultCacheAllowlist, isEmpty);
      expect(cfg.agentAdaptiveEffort, isFalse);
      expect(cfg.agentCacheAccounting, isFalse);
    });

    test('opt-in eksplisit terbaca, termasuk allowlist list', () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  mock: {}
agent:
  stabilize_prefix: true
  tool_result_cache: true
  tool_result_cache_allowlist:
    - memory_search
    - web_fetch
  adaptive_effort: true
  cache_accounting: true
''');
      expect(issues.where((i) => i.fatal), isEmpty);
      expect(cfg.agentStabilizePrefix, isTrue);
      expect(cfg.agentToolResultCache, isTrue);
      expect(cfg.agentToolResultCacheAllowlist, ['memory_search', 'web_fetch']);
      expect(cfg.agentAdaptiveEffort, isTrue);
      expect(cfg.agentCacheAccounting, isTrue);
    });

    test('tool_result_cache tanpa allowlist tetap fail-closed di sisi wiring',
        () {
      final (cfg, _) = TikoConfig.parse('''
providers:
  mock: {}
agent:
  tool_result_cache: true
''');
      expect(cfg.agentToolResultCache, isTrue);
      expect(cfg.agentToolResultCacheAllowlist, isEmpty);
    });

    test('whitelist /v1/config/agent memuat lima knob baru', () {
      const expected = [
        'agent.stabilize_prefix',
        'agent.tool_result_cache',
        'agent.tool_result_cache_allowlist',
        'agent.adaptive_effort',
        'agent.cache_accounting',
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
}
