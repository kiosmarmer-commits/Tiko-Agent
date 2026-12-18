import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  test('compactor_recursive_summary default off dan dapat diaktifkan', () {
    final (defaultCfg, defaultIssues) = TikoConfig.parse('agent: {}\n');
    expect(defaultIssues, isEmpty);
    expect(defaultCfg.compactorRecursiveSummary, isFalse);

    final (cfg, issues) = TikoConfig.parse('''
agent:
  compactor_recursive_summary: true
''');
    expect(issues, isEmpty);
    expect(cfg.compactorRecursiveSummary, isTrue);
  });
}
