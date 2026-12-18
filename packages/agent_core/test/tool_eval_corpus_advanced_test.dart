import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  final cases = ToolEvalCorpus.advancedToolSelectionCases;

  test('advanced corpus has unique ids and declared tools', () {
    expect(cases.map((c) => c.id).toSet().length, cases.length);
    for (final caseValue in cases) {
      for (final tool in caseValue.expectedTools) {
        expect(ToolEvalCorpus.coveredAdvancedTools.contains(tool), isTrue);
      }
      for (final tool in caseValue.expectedParallelTools) {
        expect(ToolEvalCorpus.coveredAdvancedTools.contains(tool), isTrue);
      }
      for (final turn in caseValue.turns) {
        for (final tool in turn.expectedTools) {
          expect(ToolEvalCorpus.coveredAdvancedTools.contains(tool), isTrue);
        }
      }
    }
  });

  test('advanced corpus runs through the existing eval harness', () async {
    final harness = EvalHarness(
      runner: (caseValue) async {
        final expected = caseValue.turns.isNotEmpty
            ? caseValue.turns.map((turn) => turn.expectedTools).toList()
            : caseValue.kind == EvalKind.toolParallel
            ? [caseValue.expectedParallelTools]
            : [caseValue.expectedTools];
        return EvalTurnResult(
          text: 'selesai',
          success: true,
          toolCalls: [
            for (final tools in expected)
              for (final name in tools)
                ToolCallTrace(
                  name: name,
                  args: const {},
                  isError: false,
                  durationMs: 1,
                ),
          ],
        );
      },
    );
    final report = await harness.run(cases, label: 'advanced-tool-corpus');
    expect(report.results, hasLength(cases.length));
    expect(report.toolPrecisionRate, 1.0);
    expect(report.toolIrrelevanceRate, 1.0);
    expect(report.toolParallelRate, 1.0);
    expect(report.toolMultiTurnRate, 1.0);
  });
}
