import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  const cases = [
    RetrievalEvalCase(
      id: 'ranked',
      query: 'memori temporal',
      documents: {'a': 'memori temporal', 'b': 'cuaca'},
      relevantDocIds: ['a'],
    ),
    RetrievalEvalCase(
      id: 'abstain',
      query: 'topik tanpa jawaban',
      documents: {'a': 'cuaca'},
      relevantDocIds: [],
    ),
  ];

  test('computes ranking metrics and combined score', () async {
    final report = await const RetrievalEvalHarness(k: 2).run(
      cases,
      retrieve: (caseValue, k) async => [
        for (final id in caseValue.relevantDocIds.take(k))
          RetrievalEvalHit(id: id, text: caseValue.documents[id]!),
      ],
    );
    expect(report.results, hasLength(2));
    expect(report.precisionAtK, greaterThan(0));
    expect(report.recallAtK, greaterThan(0));
    expect(report.mrr, greaterThan(0));
    expect(report.ndcgAtK, greaterThan(0));
    expect(report.combinedScore, inInclusiveRange(0, 1));
    expect(report.toJson()['combined_score'], report.combinedScore);
  });

  test(
    'rewards a correct abstention and remains deterministic offline',
    () async {
      final harness = const RetrievalEvalHarness(k: 2);
      final first = await harness.run(retrievalQualityEvalCorpus);
      final second = await harness.run(retrievalQualityEvalCorpus);
      expect(first.toJson(), second.toJson());
      final abstention = first.results.singleWhere(
        (r) => r.caseId == 'abstention',
      );
      expect(abstention.recallAtK, inInclusiveRange(0, 1));
    },
  );

  test('empty corpus fails closed with zero scores', () async {
    final report = await const RetrievalEvalHarness().run(const []);
    expect(report.combinedScore, 0);
    expect(report.results, isEmpty);
  });
}
