import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

/// Runner terskrip: memetakan prompt ke trace tool yang dipanggil "model".
EvalTurnResult _turn({
  required String text,
  List<ToolCallTrace> toolCalls = const [],
  int tokens = 10,
}) =>
    EvalTurnResult(
      text: text,
      success: true,
      tokensUsed: tokens,
      toolCalls: toolCalls,
    );

ToolCallTrace _call(String name, {bool isError = false}) => ToolCallTrace(
      name: name,
      args: const {},
      isError: isError,
      durationMs: 1,
    );

void main() {
  final cases = ToolEvalCorpus.toolSelectionCases;

  group('integritas korpus', () {
    test('id unik dan prompt tidak kosong', () {
      final ids = cases.map((c) => c.id).toSet();
      expect(ids.length, cases.length, reason: 'id kasus harus unik');
      for (final c in cases) {
        expect(c.id, isNotEmpty);
        expect(
          c.prompt.isNotEmpty || c.turns.isNotEmpty,
          isTrue,
          reason: '${c.id} butuh prompt atau turns',
        );
      }
    });

    test('hanya mencakup tool yang dideklarasikan coveredTools', () {
      for (final c in cases) {
        for (final t in c.expectedTools) {
          expect(ToolEvalCorpus.coveredTools.contains(t), isTrue,
              reason: '${c.id} merujuk tool tak dikenal: $t');
        }
        for (final t in c.expectedParallelTools) {
          expect(ToolEvalCorpus.coveredTools.contains(t), isTrue,
              reason: '${c.id} merujuk tool tak dikenal: $t');
        }
        for (final turn in c.turns) {
          for (final t in turn.expectedTools) {
            expect(ToolEvalCorpus.coveredTools.contains(t), isTrue,
                reason: '${c.id} merujuk tool tak dikenal: $t');
          }
        }
      }
    });

    test('konsistensi kind vs field', () {
      for (final c in cases) {
        switch (c.kind) {
          case EvalKind.toolIrrelevance:
            expect(c.expectedTools, isEmpty, reason: c.id);
            expect(c.expectedParallelTools, isEmpty, reason: c.id);
            expect(c.turns, isEmpty, reason: c.id);
          case EvalKind.toolParallel:
            expect(c.expectedParallelTools, isNotEmpty, reason: c.id);
            expect(c.turns, isEmpty, reason: c.id);
          case EvalKind.toolMultiTurn:
            expect(c.turns.length >= 2, isTrue, reason: c.id);
            expect(c.expectedParallelTools, isEmpty, reason: c.id);
          default:
            expect(c.expectedTools, isNotEmpty, reason: c.id);
            expect(c.turns, isEmpty, reason: c.id);
        }
      }
    });

    test('kasus irrelevance tidak selalu ada di kind lain', () {
      expect(
        cases.any((c) => c.kind == EvalKind.toolIrrelevance),
        isTrue,
      );
      expect(
        cases.any((c) => c.kind == EvalKind.toolParallel),
        isTrue,
      );
      expect(
        cases.any((c) => c.kind == EvalKind.toolMultiTurn),
        isTrue,
      );
    });
  });

  group('eksekusi deterministik via EvalHarness', () {
    test('pemilihan yang benar: seluruh kasus lolos', () async {
      final harness = EvalHarness(
        runner: (c) async {
          final wanted = c.turns.isNotEmpty
              ? c.turns.map((t) => t.expectedTools).toList()
              : null;
          if (wanted != null) {
            return _turn(
              text: 'selesai',
              toolCalls: [for (final s in wanted.expand((e) => e)) _call(s)],
            );
          }
          if (c.kind == EvalKind.toolIrrelevance) {
            return _turn(text: 'penjelasan tanpa tool');
          }
          if (c.kind == EvalKind.toolParallel) {
            return _turn(
              text: 'selesai',
              toolCalls: [
                for (final t in c.expectedParallelTools) _call(t),
              ],
            );
          }
          return _turn(
            text: 'selesai',
            toolCalls: [for (final t in c.expectedTools) _call(t)],
          );
        },
      );
      final report = await harness.run(cases, label: 'tool-corpus-benar');

      expect(report.results, hasLength(cases.length));
      expect(report.toolPrecisionRate, 1.0);
      expect(report.toolIrrelevanceRate, 1.0);
      expect(report.toolParallelRate, 1.0);
      expect(report.toolMultiTurnRate, 1.0);
      expect(report.toolErrorRate, 0.0);
    });

    test('pemilihan yang salah: kasus relevan gagal dengan alasan jelas',
        () async {
      final harness = EvalHarness(
        runner: (c) async {
          if (c.kind == EvalKind.toolIrrelevance) {
            // false-positive: memanggil tool padahal tak perlu.
            return _turn(text: 'oke', toolCalls: [_call('pkg_lookup')]);
          }
          if (c.kind == EvalKind.toolParallel) {
            // berlebih: satu tool ekstra.
            return _turn(
              text: 'oke',
              toolCalls: [
                _call('pkg_lookup'),
                _call('doc_create'),
                _call('notebook_edit'),
              ],
            );
          }
          if (c.kind == EvalKind.toolMultiTurn) {
            // giliran terakhir salah tool.
            return _turn(
              text: 'oke',
              toolCalls: [_call('pkg_lookup')],
            );
          }
          // toolPrecision: tool yang salah.
          return _turn(text: 'oke', toolCalls: [_call('web_search')]);
        },
      );
      final report = await harness.run(cases, label: 'tool-corpus-salah');

      expect(report.toolPrecisionRate, 0.0);
      expect(report.toolIrrelevanceRate, 0.0);
      expect(report.toolParallelRate, 0.0);
      expect(report.toolMultiTurnRate, 0.0);
      final failed = report.results.where((r) => !r.passed).toList();
      expect(failed, hasLength(cases.length));
      expect(
        failed.every((r) => (r.failureReason ?? '').isNotEmpty),
        isTrue,
      );
    });
  });
}
