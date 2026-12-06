import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

EvalTurnResult _turn({
  required String text,
  bool success = true,
  List<ToolCallTrace> toolCalls = const [],
  int tokens = 10,
}) =>
    EvalTurnResult(
      text: text,
      success: success,
      tokensUsed: tokens,
      toolCalls: toolCalls,
    );

void main() {
  group('tool_irrelevance', () {
    test('lolos bila tidak ada panggilan tool', () async {
      final harness = EvalHarness(
        runner: (c) async => _turn(text: 'Paris adalah ibu kota Prancis.'),
      );
      final report = await harness.run([
        const EvalCase(
          id: 'ir-1',
          kind: EvalKind.toolIrrelevance,
          prompt: 'Apa ibu kota Prancis?',
          expectedContains: ['paris'],
        ),
      ]);
      expect(report.results.single.passed, isTrue);
      expect(report.toolIrrelevanceRate, 1.0);
    });

    test('gagal bila model memanggil tool yang tidak perlu', () async {
      final harness = EvalHarness(
        runner: (c) async => _turn(
          text: 'Paris.',
          toolCalls: [
            const ToolCallTrace(
              name: 'http_request',
              args: {},
              isError: false,
              durationMs: 5,
            ),
          ],
        ),
      );
      final report = await harness.run([
        const EvalCase(
          id: 'ir-2',
          kind: EvalKind.toolIrrelevance,
          prompt: 'Apa ibu kota Prancis?',
        ),
      ]);
      final r = report.results.single;
      expect(r.passed, isFalse);
      expect(r.failureReason, contains('tidak perlu'));
    });
  });

  group('tool_parallel', () {
    EvalCase parallelCase(List<String> target) => EvalCase(
          id: 'par-1',
          kind: EvalKind.toolParallel,
          prompt: 'cek cuaca 3 kota',
          expectedParallelTools: target,
        );

    test('lolos bila set tool persis target', () async {
      final harness = EvalHarness(
        runner: (c) async => _turn(
          text: 'selesai',
          toolCalls: [
            for (final t in c.expectedParallelTools)
              ToolCallTrace(
                name: t,
                args: const {},
                isError: false,
                durationMs: 1,
              ),
          ],
        ),
      );
      final report = await harness.run([parallelCase(['wx_a', 'wx_b', 'wx_c'])]);
      expect(report.results.single.passed, isTrue);
      expect(report.toolParallelRate, 1.0);
    });

    test('gagal bila ada tool kurang atau berlebih', () async {
      final harness = EvalHarness(
        runner: (c) async => _turn(
          text: 'selesai',
          toolCalls: [
            const ToolCallTrace(
              name: 'wx_a',
              args: {},
              isError: false,
              durationMs: 1,
            ),
            const ToolCallTrace(
              name: 'wx_b',
              args: {},
              isError: false,
              durationMs: 1,
            ),
            const ToolCallTrace(
              name: 'wx_extra',
              args: {},
              isError: false,
              durationMs: 1,
            ),
          ],
        ),
      );
      final report = await harness.run([parallelCase(['wx_a', 'wx_b', 'wx_c'])]);
      final r = report.results.single;
      expect(r.passed, isFalse);
      expect(r.failureReason, contains('tidak persis'));
    });
  });

  group('tool_multi_turn', () {
    test('semua giliran terpenuhi -> lolos, token terakumulasi', () async {
      var call = 0;
      final harness = EvalHarness(
        runner: (c) async {
          call++;
          if (call == 1) {
            return _turn(
              text: 'mencari tiket',
              toolCalls: [
                const ToolCallTrace(
                  name: 'flight_search',
                  args: {},
                  isError: false,
                  durationMs: 2,
                ),
              ],
              tokens: 5,
            );
          }
          return _turn(text: 'harga USD 300', tokens: 7);
        },
      );
      final report = await harness.run([
        const EvalCase(
          id: 'mt-1',
          kind: EvalKind.toolMultiTurn,
          prompt: '',
          turns: [
            EvalTurnCase(
              prompt: 'cari tiket ke Tokyo',
              expectedTools: {'flight_search'},
            ),
            EvalTurnCase(
              prompt: 'berapa harganya?',
              expectedContains: ['usd 300'],
            ),
          ],
        ),
      ]);
      final r = report.results.single;
      expect(r.passed, isTrue);
      expect(r.tokensUsed, 12);
      expect(r.toolNames, contains('flight_search'));
      expect(report.toolMultiTurnRate, 1.0);
    });

    test('kegagalan giliran 2 menggagalkan kasus dengan sebab jelas',
        () async {
      final harness = EvalHarness(
        runner: (c) async => _turn(text: 'oke'),
      );
      final report = await harness.run([
        const EvalCase(
          id: 'mt-2',
          kind: EvalKind.toolMultiTurn,
          prompt: '',
          turns: [
            EvalTurnCase(prompt: 'turn 1'),
            EvalTurnCase(
              prompt: 'turn 2',
              expectedTools: {'book_flight'},
            ),
          ],
        ),
      ]);
      final r = report.results.single;
      expect(r.passed, isFalse);
      expect(r.failureReason, contains('giliran 2'));
    });
  });

  test('fromJson/toJson roundtrip kind baru', () {
    final c = EvalCase.fromJson({
      'id': 'x',
      'kind': 'tool_parallel',
      'prompt': 'p',
      'expected_parallel_tools': ['a', 'b'],
    });
    expect(c.kind, EvalKind.toolParallel);
    expect(c.expectedParallelTools, ['a', 'b']);

    final m = EvalCase.fromJson({
      'id': 'y',
      'kind': 'tool_multi_turn',
      'prompt': 'p',
      'turns': [
        {
          'prompt': 't1',
          'expected_tools': ['a'],
        },
        {'prompt': 't2'},
      ],
    });
    expect(m.kind, EvalKind.toolMultiTurn);
    expect(m.turns.length, 2);
    expect(m.turns.first.expectedTools, {'a'});
    expect(m.toJson()['turns'], isA<List<dynamic>>());
  });

  test('summary JSON memuat rate BFCL baru', () async {
    final harness = EvalHarness(
      runner: (c) async => _turn(text: 'ok'),
    );
    final report = await harness.run([
      const EvalCase(
        id: 's1',
        kind: EvalKind.toolIrrelevance,
        prompt: 'p',
      ),
    ]);
    final json = report.toJson();
    expect(json['summary']['tool_irrelevance_rate'], 1.0);
    expect(json['summary']['tool_parallel_rate'], 0.0);
    expect(json['summary']['tool_multi_turn_rate'], 0.0);
  });
}
