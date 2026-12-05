import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

/// Fase 55 — wiring config: `agent.deliberation` (default ON) dan
/// `adversarial_twin.auto_on_high_risk` (default OFF, opt-in kedua).
void main() {
  group('agent.deliberation', () {
    test('default ON', () {
      final (cfg, _) = TikoConfig.parse('providers:\n  mock: {}\n');
      expect(cfg.agentDeliberation, isTrue);
    });

    test('dapat dimatikan eksplisit (deliberation: false)', () {
      final (cfg, _) = TikoConfig.parse('''
providers:
  mock: {}
agent:
  deliberation: false
''');
      expect(cfg.agentDeliberation, isFalse);
    });
  });

  group('adversarial_twin.auto_on_high_risk', () {
    test('default OFF', () {
      final (cfg, _) = TikoConfig.parse('providers:\n  mock: {}\n');
      expect(cfg.adversarialTwin.autoOnHighRisk, isFalse);
      expect(cfg.adversarialTwin.enabled, isFalse);
    });

    test('opt-in eksplisit terbaca; tanpa enabled tetap tidak aktif', () {
      final (cfg, _) = TikoConfig.parse('''
providers:
  mock: {}
adversarial_twin:
  auto_on_high_risk: true
''');
      expect(cfg.adversarialTwin.autoOnHighRisk, isTrue);
      expect(cfg.adversarialTwin.enabled, isFalse);
    });
  });
}
