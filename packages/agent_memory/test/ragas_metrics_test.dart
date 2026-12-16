import 'dart:io';

import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  const eval = RagasEvaluator();

  group('RagasEvaluator — proksi leksikal deterministik (docs/101)', () {
    test('jawaban sempurna didukung konteks → faithfulness & recall 1.0', () {
      final score = eval.score(const RagasCase(
        question: 'Apa ibukota Indonesia?',
        answer: 'Ibukota Indonesia adalah Jakarta.',
        groundTruth: 'Ibukota Indonesia adalah Jakarta.',
        contexts: [
          'Jakarta adalah ibukota Indonesia sejak kemerdekaan.',
        ],
      ));
      expect(score.faithfulness, 1.0);
      expect(score.contextRecall, 1.0);
      expect(score.contextPrecision, 1.0);
      expect(score.answerRelevancy, greaterThan(0.0));
    });

    test('klaim tidak didukung konteks menurunkan faithfulness', () {
      final score = eval.score(const RagasCase(
        question: 'Apa ibukota Indonesia?',
        answer: 'Ibukota Indonesia Jakarta. Gunung tertinggi dunia Everest.',
        groundTruth: 'Ibukota Indonesia adalah Jakarta.',
        contexts: [
          'Jakarta adalah ibukota Indonesia sejak kemerdekaan.',
        ],
      ));
      expect(score.faithfulness, closeTo(0.5, 1e-9));
    });

    test('jawaban tanpa klaim bernilai token → faithfulness 0 (fail-closed)',
        () {
      final score = eval.score(const RagasCase(
        question: 'Apa ibukota Indonesia?',
        answer: '',
        groundTruth: 'Jakarta.',
        contexts: ['Jakarta ibukota.'],
      ));
      expect(score.faithfulness, 0.0);
      expect(score.answerRelevancy, 0.0);
    });

    test('context precision menghargai peringkat: chunk relevan lebih atas',
        () {
      RagasCase build(List<String> contexts) => RagasCase(
            question: 'q?',
            answer: 'jawaban lengkap detail fakta',
            groundTruth: 'fakta spesifik tentang orbit bulan dan fase',
            contexts: contexts,
          );
      final good = eval.score(build([
        'orbit bulan dan fase bergantung posisi relatif terhadap matahari',
        'cuaca di jakarta tropis dengan dua musim',
      ]));
      final bad = eval.score(build([
        'cuaca di jakarta tropis dengan dua musim',
        'orbit bulan dan fase bergantung posisi relatif terhadap matahari',
      ]));
      expect(good.contextPrecision, greaterThan(bad.contextPrecision));
      // Recall tidak peduli urutan — keduanya sama.
      expect(good.contextRecall, bad.contextRecall);
    });

    test('ground truth tanpa atribusi konteks → recall 0 (fail-closed)', () {
      final score = eval.score(const RagasCase(
        question: 'q?',
        answer: 'jawaban',
        groundTruth: 'populasi penduduk indonesia mencapai 280 juta jiwa',
        contexts: ['resep rendang padang memakai santan kelapa'],
      ));
      expect(score.contextRecall, 0.0);
      expect(score.contextPrecision, 0.0);
    });

    test('stopword dan token pendek dikecualikan dari penilaian', () {
      final score = eval.score(const RagasCase(
        question: 'Apa itu API?',
        answer: 'API antarmuka.',
        groundTruth: 'API adalah antarmuka.',
        contexts: ['API: antarmuka program.'],
      ));
      // Token isi: "api", "antarmuka" — didukung penuh.
      expect(score.faithfulness, 1.0);
      expect(score.contextRecall, 1.0);
    });

    test('ambang support di-clamp ke rentang wajar', () {
      const lax = RagasConfig(supportThreshold: 0.01);
      const strict = RagasConfig(supportThreshold: 0.99);
      expect(lax.clamped, 0.1);
      expect(strict.clamped, 0.9);
    });
  });

  group('RagasAggregate', () {
    test('rata-rata dan null untuk daftar kosong', () {
      expect(RagasAggregate.of(const []), isNull);
      final agg = RagasAggregate.of(const [
        RagasScore(
          faithfulness: 1.0,
          answerRelevancy: 0.5,
          contextPrecision: 0.8,
          contextRecall: 0.6,
        ),
        RagasScore(
          faithfulness: 0.0,
          answerRelevancy: 0.5,
          contextPrecision: 0.2,
          contextRecall: 0.4,
        ),
      ]);
      expect(agg!.cases, 2);
      expect(agg.faithfulness, closeTo(0.5, 1e-9));
      expect(agg.contextPrecision, closeTo(0.5, 1e-9));
      expect(agg.toJson().containsKey('faithfulness'), isTrue);
    });
  });

  group('RagBenchmark — wiring ragas additive (docs/101)', () {
    test('fixture dengan answer+ground_truth menghasilkan agregat ragas',
        () async {
      final fixture = RagBenchmarkFixture.fromJson({
        'documents': {
          'd1': 'Jakarta adalah ibukota Indonesia sejak kemerdekaan.',
        },
        'cases': [
          {
            'query': 'apa ibukota indonesia',
            'relevant_doc_ids': ['d1'],
            'answer': 'Ibukota Indonesia adalah Jakarta.',
            'ground_truth': 'Ibukota Indonesia adalah Jakarta.',
          },
        ],
      });
      final pipeline = RagPipeline(
        dense: BruteForceVectorIndex(),
        lexical: FtsIndex('${Directory.systemTemp.path}/ragas_fts.json'),
      );
      await pipeline.ingest('d1', fixture.documents['d1']!);
      final report = await RagBenchmark(k: 2).run(pipeline, fixture.cases);
      expect(report.ragas, isNotNull);
      expect(report.ragas!.faithfulness, 1.0);
      expect(report.toJson()['ragas'], isNotNull);
      expect(
        (report.perCase.single['ragas'] as Map)['faithfulness'],
        1.0,
      );
    });

    test('fixture lama tanpa answer/ground_truth tetap valid tanpa ragas',
        () async {
      final fixture = RagBenchmarkFixture.fromJson({
        'documents': {
          'd1': 'Jakarta adalah ibukota Indonesia sejak kemerdekaan.',
        },
        'cases': [
          {
            'query': 'apa ibukota indonesia',
            'relevant_doc_ids': ['d1'],
          },
        ],
      });
      final pipeline = RagPipeline(
        dense: BruteForceVectorIndex(),
        lexical: FtsIndex('${Directory.systemTemp.path}/ragas_fts.json'),
      );
      await pipeline.ingest('d1', fixture.documents['d1']!);
      final report = await RagBenchmark(k: 2).run(pipeline, fixture.cases);
      expect(report.ragas, isNull);
      expect(report.toJson().containsKey('ragas'), isFalse);
    });
  });
}
