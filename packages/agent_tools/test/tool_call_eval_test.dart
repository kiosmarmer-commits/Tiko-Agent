import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  group('runToolCallEval scoring', () {
    test('exact match: panggilan identik → passed', () async {
      final report = await runToolCallEval(
        dataset: const ToolCallDataset(
          name: 't',
          description: '',
          cases: [
            ToolCallCase(
              id: 'c1',
              question: 'q',
              tools: [],
              expectedCalls: [
                ToolInvocation(name: 'get_weather', arguments: {
                  'city': 'Jakarta',
                }),
              ],
            ),
          ],
        ),
        caller: (_) async => const [
          ToolInvocation(name: 'get_weather', arguments: {
            'city': 'Jakarta',
          }),
        ],
      );
      expect(report.passedCount, 1);
      expect(report.results.first.exactMatch, isTrue);
      expect(report.results.first.looseMatch, isTrue);
    });

    test('urutan argumen beda tapi set sama → tetap exact (order-insensitive)',
        () async {
      final report = await runToolCallEval(
        dataset: const ToolCallDataset(
          name: 't',
          description: '',
          cases: [
            ToolCallCase(
              id: 'c1',
              question: 'q',
              tools: [],
              expectedCalls: [
                ToolInvocation(name: 'send', arguments: {
                  'a': 1,
                  'b': 2,
                }),
              ],
            ),
          ],
        ),
        caller: (_) async => const [
          ToolInvocation(name: 'send', arguments: {
            'b': 2,
            'a': 1,
          }),
        ],
      );
      expect(report.results.first.exactMatch, isTrue);
    });

    test('nama cocok argumen salah → loose true, exact false', () async {
      final report = await runToolCallEval(
        dataset: const ToolCallDataset(
          name: 't',
          description: '',
          cases: [
            ToolCallCase(
              id: 'c1',
              question: 'q',
              tools: [],
              expectedCalls: [
                ToolInvocation(name: 'get_weather', arguments: {
                  'city': 'Jakarta',
                }),
              ],
            ),
          ],
        ),
        caller: (_) async => const [
          ToolInvocation(name: 'get_weather', arguments: {
            'city': 'Tokyo',
          }),
        ],
      );
      final r = report.results.first;
      expect(r.exactMatch, isFalse);
      expect(r.looseMatch, isTrue);
      expect(r.passed, isFalse);
    });

    test('multi-call: urutan panggilan tidak sensitif, jumlah sensitif',
        () async {
      final dataset = const ToolCallDataset(
        name: 't',
        description: '',
        cases: [
          ToolCallCase(
            id: 'c1',
            question: 'q',
            tools: [],
            expectedCalls: [
              ToolInvocation(name: 'a'),
              ToolInvocation(name: 'b'),
            ],
          ),
        ],
      );
      final swapped = await runToolCallEval(
        dataset: dataset,
        caller: (_) async => const [ToolInvocation(name: 'b'), ToolInvocation(name: 'a')],
      );
      expect(swapped.results.first.exactMatch, isTrue);

      final missing = await runToolCallEval(
        dataset: dataset,
        caller: (_) async => const [ToolInvocation(name: 'a')],
      );
      expect(missing.results.first.exactMatch, isFalse);
      expect(missing.results.first.looseMatch, isFalse);
    });

    test('caller melempar error → kasus gagal, run tetap selesai', () async {
      final report = await runToolCallEval(
        dataset: const ToolCallDataset(
          name: 't',
          description: '',
          cases: [
            ToolCallCase(id: 'c1', question: 'q', tools: [], expectedCalls: []),
            ToolCallCase(id: 'c2', question: 'q', tools: [], expectedCalls: []),
          ],
        ),
        caller: (c) async {
          if (c.id == 'c1') throw StateError('boom');
          return const [];
        },
      );
      expect(report.total, 2);
      expect(report.results.first.error, contains('boom'));
      expect(report.results.first.passed, isFalse);
      expect(report.results.last.passed, isTrue);
      expect(report.passedCount, 1);
    });
  });

  group('dataset encode/decode', () {
    test('roundtrip JSON dataset', () {
      final ds = builtInToolCallDataset();
      final decoded = ToolCallDataset.decode(ds.encode());
      expect(decoded.name, ds.name);
      expect(decoded.cases.length, ds.cases.length);
      expect(decoded.cases.first.expectedCalls.first.name,
          ds.cases.first.expectedCalls.first.name);
    });
  });

  group('heuristic caller', () {
    test('baseline: kasus keyword-exact lolos, no-tool tidak memanggil',
        () async {
      final ds = builtInToolCallDataset();
      final report = await runToolCallEval(
        dataset: ds,
        caller: const HeuristicToolCallCaller().call,
      );
      expect(report.total, ds.cases.length);
      final noTool = report.results
          .firstWhere((r) => r.caseId == 'no-tool-needed');
      expect(noTool.actual, isEmpty);
      expect(noTool.passed, isTrue);
    });

    test('builtin dataset berisi 15 kasus read-only', () {
      final ds = builtInToolCallDataset();
      expect(ds.cases.length, 15);
      for (final c in ds.cases) {
        expect(c.id, isNotEmpty);
        final names = c.expectedCalls.map((e) => e.name);
        expect(
          names.every((n) => !n.contains('delete') && !n.contains('write')),
          isTrue,
        );
      }
    });
  });
}
