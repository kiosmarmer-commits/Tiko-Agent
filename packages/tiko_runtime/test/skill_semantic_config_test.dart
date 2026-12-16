import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

void main() {
  group('config knobs skill semantik (docs/104)', () {
    test('default off + threshold 0.82', () {
      final cfg = TikoConfig.parse('').$1;
      expect(cfg.skillSemantic, isFalse);
      expect(cfg.skillSemanticThreshold, 0.82);
    });

    test('parse dari YAML agent.skill_semantic*', () {
      final (cfg, issues) = TikoConfig.parse('''
agent:
  skill_semantic: true
  skill_semantic_threshold: 0.7
''');
      expect(issues, isEmpty);
      expect(cfg.skillSemantic, isTrue);
      expect(cfg.skillSemanticThreshold, 0.7);
    });

    test('threshold di luar 0..1 → fallback default 0.82', () {
      final (cfg, _) = TikoConfig.parse('''
agent:
  skill_semantic: true
  skill_semantic_threshold: 1.5
''');
      expect(cfg.skillSemanticThreshold, 0.82);
    });

    test('tipe salah → default fail-closed', () {
      final (cfg, _) = TikoConfig.parse('''
agent:
  skill_semantic: "yes"
  skill_semantic_threshold: "tinggi"
''');
      expect(cfg.skillSemantic, isFalse);
      expect(cfg.skillSemanticThreshold, 0.82);
    });
  });
}
