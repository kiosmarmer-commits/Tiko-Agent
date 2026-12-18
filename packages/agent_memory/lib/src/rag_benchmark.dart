import 'dart:convert';
import 'dart:io';

import 'rag_pipeline.dart';
import 'ragas_metrics.dart';
import 'self_rag_controller.dart';

/// EVAL-01 (audit 2026-11-28 §9.4) — benchmark RAG deterministik dengan
/// fixture berlabel. Harness membangun pipeline dari korpus fixture,
/// menjalankan query berlabel, dan menghitung precision/recall@k plus
/// tingkat keputusan evidence gate. Korpus & query berasal dari fixture
/// eksternal (file JSON) sehingga angka baseline bisa direplay dan
/// digate di CI tanpa korpus eksternal berbayar.
class RagBenchmarkCase {
  const RagBenchmarkCase({
    required this.query,
    required this.relevantDocIds,
    this.answer,
    this.groundTruth,
    this.description,
  });

  factory RagBenchmarkCase.fromJson(Map<String, dynamic> json) =>
      RagBenchmarkCase(
        query: json['query'] as String? ?? '',
        relevantDocIds: [
          for (final v in json['relevant_doc_ids'] as List? ?? const [])
            if (v is String) v,
        ],
        answer: json['answer'] as String?,
        groundTruth: json['ground_truth'] as String?,
        description: json['description'] as String?,
      );

  /// Query user (bisa paraphrase dari isi dokumen).
  final String query;

  /// docId yang dianggap relevan; KOSONG = kasus distraktor — diharapkan
  /// tidak mengembalikan hit relevan dan evidence gate menolak.
  final List<String> relevantDocIds;

  /// Jawaban sistem untuk metrik ragas (docs/101); opsional — bila [answer]
  /// dan [groundTruth] keduanya terisi, benchmark juga menghitung skor
  /// ragas deterministik untuk kasus ini.
  final String? answer;

  /// Jawaban referensi (ground truth) untuk metrik ragas; opsional.
  final String? groundTruth;
  final String? description;
}

class RagBenchmarkReport {
  const RagBenchmarkReport({
    required this.totalCases,
    required this.relevantCases,
    required this.distractorCases,
    required this.precisionAtK,
    required this.recallAtK,
    required this.gateAcceptedRelevant,
    required this.gateRejectedDistractor,
    required this.perCase,
    this.ragas,
  });

  final int totalCases;
  final int relevantCases;
  final int distractorCases;

  /// Rata-rata precision@k pada kasus relevan (0..1).
  final double precisionAtK;

  /// Rata-rata recall@k pada kasus relevan (0..1).
  final double recallAtK;

  /// Proporsi kasus relevan yang diterima evidence gate (0..1).
  final double gateAcceptedRelevant;

  /// Proporsi kasus distraktor yang ditolak evidence gate (0..1).
  final double gateRejectedDistractor;

  final List<Map<String, dynamic>> perCase;

  /// Agregat metrik ragas (docs/101) — null bila tidak ada kasus dengan
  /// `answer` + `ground_truth` lengkap (additive, fixture lama tetap valid).
  final RagasAggregate? ragas;

  double get combinedScore {
    final retrieval = (precisionAtK + recallAtK) / 2;
    final quality = ragas;
    if (quality == null) return retrieval;
    final answerQuality =
        (quality.faithfulness +
            quality.answerRelevancy +
            quality.contextPrecision +
            quality.contextRecall) /
        4;
    return retrieval * 0.6 + answerQuality * 0.4;
  }

  Map<String, dynamic> toJson() => {
        'total_cases': totalCases,
        'relevant_cases': relevantCases,
        'distractor_cases': distractorCases,
        'precision_at_k': precisionAtK,
        'recall_at_k': recallAtK,
        'combined_score': combinedScore,
        'gate_accepted_relevant': gateAcceptedRelevant,
        'gate_rejected_distractor': gateRejectedDistractor,
        if (ragas != null) 'ragas': ragas!.toJson(),
        'per_case': perCase,
      };
}

/// Fixture benchmark: korpus dokumen + kasus berlabel.
class RagBenchmarkFixture {
  const RagBenchmarkFixture({required this.documents, required this.cases});

  factory RagBenchmarkFixture.fromJson(Map<String, dynamic> json) =>
      RagBenchmarkFixture(
        documents: {
          for (final e in (json['documents'] as Map<String, dynamic>? ?? {})
              .entries)
            e.key: '${e.value}',
        },
        cases: [
          for (final v in json['cases'] as List? ?? const [])
            if (v is Map<String, dynamic>) RagBenchmarkCase.fromJson(v),
        ],
      );

  factory RagBenchmarkFixture.fromFile(String path) =>
      RagBenchmarkFixture.fromJson(
        jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>,
      );

  final Map<String, String> documents;
  final List<RagBenchmarkCase> cases;
}

class RagBenchmark {
  const RagBenchmark({
    this.k = 4,
    this.gate = const SelfRagController(),
    this.ragasEvaluator = const RagasEvaluator(),
  });

  final int k;
  final SelfRagController gate;

  /// Evaluator metrik ragas deterministik (docs/101) untuk kasus yang
  /// melengkapi `answer` + `ground_truth`.
  final RagasEvaluator ragasEvaluator;

  /// Menjalankan benchmark di atas [pipeline]. Pipeline diasumsikan sudah
  /// berisi korpus (mis. dari [RagBenchmarkFixture.documents]).
  Future<RagBenchmarkReport> run(
    RagPipeline pipeline,
    List<RagBenchmarkCase> cases,
  ) async {
    var relevantCount = 0;
    var distractorCount = 0;
    var precisionSum = 0.0;
    var recallSum = 0.0;
    var gateAccepted = 0;
    var gateRejected = 0;
    final perCase = <Map<String, dynamic>>[];
    final ragasScores = <RagasScore>[];

    for (final c in cases) {
      final result = await pipeline.retrieve(c.query, k: k);
      final hitDocs = result.hits.map((h) => h.chunk.docId).toSet();
      final relevant = c.relevantDocIds.toSet();
      final isDistractor = relevant.isEmpty;
      final precision = isDistractor || hitDocs.isEmpty
          ? 0.0
          : hitDocs.intersection(relevant).length / hitDocs.length;
      final recall = isDistractor || relevant.isEmpty
          ? 0.0
          : hitDocs.intersection(relevant).length / relevant.length;
      final assessment = gate.assess(
        query: c.query,
        hits: result.hits,
        context: result.context,
        denseUsed: result.denseUsed,
      );
      if (isDistractor) {
        distractorCount++;
        if (!assessment.accepted) gateRejected++;
      } else {
        relevantCount++;
        precisionSum += precision;
        recallSum += recall;
        if (assessment.accepted) gateAccepted++;
      }
      // Metrik ragas (docs/101): hanya bila jawaban + ground truth lengkap
      // — additive, fixture tanpa kedua field tetap berjalan tanpa ragas.
      RagasScore? caseRagas;
      if (c.answer != null &&
          c.answer!.isNotEmpty &&
          c.groundTruth != null &&
          c.groundTruth!.isNotEmpty) {
        caseRagas = ragasEvaluator.score(RagasCase(
          question: c.query,
          answer: c.answer!,
          groundTruth: c.groundTruth!,
          contexts: [for (final h in result.hits) h.chunk.text],
        ));
        ragasScores.add(caseRagas);
      }
      perCase.add({
        'query': c.query,
        'relevant_doc_ids': c.relevantDocIds,
        'hit_doc_ids': hitDocs.toList(),
        'precision': precision,
        'recall': recall,
        'gate': assessment.status,
        if (caseRagas != null) 'ragas': caseRagas.toJson(),
        if (c.description != null) 'description': c.description,
      });
    }

    return RagBenchmarkReport(
      totalCases: cases.length,
      relevantCases: relevantCount,
      distractorCases: distractorCount,
      precisionAtK: relevantCount == 0 ? 0 : precisionSum / relevantCount,
      recallAtK: relevantCount == 0 ? 0 : recallSum / relevantCount,
      gateAcceptedRelevant:
          relevantCount == 0 ? 0 : gateAccepted / relevantCount,
      gateRejectedDistractor:
          distractorCount == 0 ? 0 : gateRejected / distractorCount,
      ragas: RagasAggregate.of(ragasScores),
      perCase: perCase,
    );
  }
}

/// F25 — Harness evaluasi memori jangka panjang bergaya LongMemEval
/// (arXiv 2410.10813, ICLR 2025): deterministik, tanpa korpus eksternal,
/// dan menguji kemampuan **bi-temporal** (Zep/Graphiti, arXiv 2501.13956) —
/// fakta ter-supersede tidak boleh bocor ke jawaban sekarang, tetapi tetap
/// harus terlihat untuk titik waktu sebelumnya.
///
/// Tipe pertanyaan (subset yang relevan untuk memori Tiko):
/// - `temporal_reasoning` — jawaban bergantung titik waktu query.
/// - `knowledge_update` — fakta lama dikoreksi fakta baru; query "sekarang"
///   harus lupa versi lama, query point-in-time tetap mengingatnya.
/// - `abstention` — memori tidak memuat jawaban; sistem harus abstain
///   (tidak mengembalikan apa pun) alih-alih mengarang.
/// - `multi_session` — jawaban tersebar di lebih dari satu sesi.

/// Tipe pertanyaan LongMemEval-style.
enum LongMemEvalType {
  temporalReasoning('temporal_reasoning'),
  knowledgeUpdate('knowledge_update'),
  abstention('abstention'),
  multiSession('multi_session');

  const LongMemEvalType(this.name);
  final String name;

  static LongMemEvalType fromName(Object? value) => LongMemEvalType.values
      .firstWhere((t) => t.name == value, orElse: () => LongMemEvalType.multiSession);
}

/// Satu sesi episode: fakta-fakta yang terekam pada waktu [at].
/// Satu fakta episode dengan jendela validitas opsional. Bentuk JSON
/// fleksibel: string polos ("Password saya adalah x") atau object
/// `{"text": ..., "valid_from": ..., "valid_until": ...}` untuk
/// mengekspresikan supersedesi eksplisit (temporal-update).
class LongMemEvalFact {
  const LongMemEvalFact({
    required this.text,
    this.validFrom,
    this.validUntil,
  });

  factory LongMemEvalFact.fromJson(Object? json) {
    if (json is Map<String, dynamic>) {
      return LongMemEvalFact(
        text: json['text']?.toString() ?? '',
        validFrom: DateTime.tryParse(json['valid_from']?.toString() ?? '')
            ?.toUtc(),
        validUntil: DateTime.tryParse(json['valid_until']?.toString() ?? '')
            ?.toUtc(),
      );
    }
    return LongMemEvalFact(text: json.toString());
  }

  final String text;
  final DateTime? validFrom;
  final DateTime? validUntil;
}

class LongMemEvalSession {
  const LongMemEvalSession({
    required this.id,
    required this.at,
    required this.facts,
  });

  factory LongMemEvalSession.fromJson(Map<String, dynamic> json) =>
      LongMemEvalSession(
        id: json['id'] as String? ?? '',
        at: DateTime.tryParse(json['at'] as String? ?? '')?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        facts: [
          for (final v in json['facts'] as List? ?? const [])
            if (v is String || v is Map<String, dynamic>)
              LongMemEvalFact.fromJson(v),
        ],
      );

  final String id;
  final DateTime at;
  final List<LongMemEvalFact> facts;

  /// Teks fakta saja (kompatibilitas dengan pemakaian lama).
  List<String> get factTexts =>
      [for (final f in facts) f.text];
}

/// Satu pertanyaan evaluasi berlabel.
class LongMemEvalQuestion {
  const LongMemEvalQuestion({
    required this.id,
    required this.type,
    required this.question,
    required this.expectTerms,
    this.forbidTerms = const [],
    this.queriedAt,
    this.expectAbstain = false,
    this.description,
  });

  factory LongMemEvalQuestion.fromJson(Map<String, dynamic> json) =>
      LongMemEvalQuestion(
        id: json['id'] as String? ?? '',
        type: LongMemEvalType.fromName(json['type']),
        question: json['question'] as String? ?? '',
        expectTerms: [
          for (final v in json['expect_terms'] as List? ?? const [])
            if (v is String) v,
        ],
        forbidTerms: [
          for (final v in json['forbid_terms'] as List? ?? const [])
            if (v is String) v,
        ],
        queriedAt: DateTime.tryParse(json['queried_at'] as String? ?? '')?.toUtc(),
        expectAbstain: json['expect_abstain'] == true,
        description: json['description'] as String?,
      );

  final String id;
  final LongMemEvalType type;
  final String question;

  /// Term (substring, case-insensitive) yang wajib tercakup jawaban.
  final List<String> expectTerms;

  /// Term yang TIDAK boleh muncul (mis. nilai lama yang sudah dikoreksi).
  final List<String> forbidTerms;

  /// Titik waktu query; null = waktu sesi terakhir (sekarang).
  final DateTime? queriedAt;

  /// True = memori harus abstain (tidak ada hit valid).
  final bool expectAbstain;
  final String? description;
}

/// Fixture evaluasi: sesi episode + pertanyaan berlabel.
class LongMemEvalFixture {
  const LongMemEvalFixture({required this.sessions, required this.questions});

  factory LongMemEvalFixture.fromJson(Map<String, dynamic> json) =>
      LongMemEvalFixture(
        sessions: [
          for (final v in json['sessions'] as List? ?? const [])
            if (v is Map<String, dynamic>) LongMemEvalSession.fromJson(v),
        ],
        questions: [
          for (final v in json['questions'] as List? ?? const [])
            if (v is Map<String, dynamic>) LongMemEvalQuestion.fromJson(v),
        ],
      );

  factory LongMemEvalFixture.fromFile(String path) =>
      LongMemEvalFixture.fromJson(
        jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>,
      );

  final List<LongMemEvalSession> sessions;
  final List<LongMemEvalQuestion> questions;

  /// Waktu sesi terakhir (baseline "sekarang" untuk pertanyaan tanpa
  /// queried_at eksplisit).
  DateTime get lastSessionAt => sessions.isEmpty
      ? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)
      : sessions.map((s) => s.at).reduce((a, b) => a.isAfter(b) ? a : b);
}

/// Abstraksi memori yang dievaluasi harness: indeks bi-temporal minimal.
/// Implementasinya bisa [InMemoryTemporalIndex] (referensi deterministik)
/// atau adapter store nyata (mis. `SqliteMemoryStore.searchAt`).
abstract class LongMemEvalMemory {
  /// Fakta (teks) yang valid pada [at] dan relevan dengan [query].
  List<String> factsValidAt(DateTime at, {required String query});
}

/// Indeks bi-temporal referensi — deterministik, pure Dart, tanpa
/// ketergantungan native. Fakta valid bila validFrom <= at < validUntil.
/// Matching token case-insensitive; skor = jumlah token query yang cocok,
/// tie-break terbaru lebih dulu. Tidak pernah melempar.
class InMemoryTemporalIndex implements LongMemEvalMemory {
  final List<_TemporalFact> _facts = [];

  void add({
    required String text,
    required DateTime recordedAt,
    DateTime? validFrom,
    DateTime? validUntil,
  }) {
    _facts.add(_TemporalFact(
      text: text,
      recordedAt: recordedAt.toUtc(),
      validFrom: validFrom?.toUtc(),
      validUntil: validUntil?.toUtc(),
    ));
  }

  /// Tandai fakta yang teksnya persis [text] berhenti berlaku mulai [asOf]
  /// (meniru `invalidateFact` pada store nyata).
  void invalidate(String text, {DateTime? asOf}) {
    final until = (asOf ?? DateTime.now().toUtc()).toUtc();
    for (final f in _facts) {
      if (f.text == text && (f.validUntil == null || f.validUntil!.isAfter(until))) {
        f.validUntil = until;
      }
    }
  }

  @override
  List<String> factsValidAt(DateTime at, {required String query}) {
    final t = at.toUtc();
    final qTokens = _tokens(query);
    final scored = <(double, DateTime, String)>[];
    for (final f in _facts) {
      // Bi-temporal dua dimensi: fakta belum terekam pada [t] (transaction
      // time) tidak boleh terlihat, sekalipun event-time-nya mencakup [t].
      if (f.recordedAt.isAfter(t)) continue;
      if (f.validFrom != null && t.isBefore(f.validFrom!)) continue;
      if (f.validUntil != null && !t.isBefore(f.validUntil!)) continue;
      final textTokens = _tokens(f.text);
      var hits = 0;
      for (final q in qTokens) {
        if (textTokens.contains(q)) hits++;
      }
      if (qTokens.isNotEmpty && hits == 0) continue;
      scored.add((hits.toDouble(), f.recordedAt, f.text));
    }
    scored.sort((a, b) {
      final byScore = b.$1.compareTo(a.$1);
      if (byScore != 0) return byScore;
      return b.$2.compareTo(a.$2);
    });
    return [for (final s in scored) s.$3];
  }

  static Set<String> _tokens(String text) => RegExp(r'[a-z0-9]+')
      .allMatches(text.toLowerCase())
      .map((m) => m.group(0)!)
      .toSet();
}

class _TemporalFact {
  _TemporalFact({
    required this.text,
    required this.recordedAt,
    this.validFrom,
    this.validUntil,
  });

  final String text;
  final DateTime recordedAt;
  DateTime? validFrom;
  DateTime? validUntil;
}

/// Laporan evaluasi LongMemEval-style: akurasi keseluruhan + per tipe.
class LongMemEvalReport {
  const LongMemEvalReport({
    required this.totalQuestions,
    required this.correct,
    required this.accuracy,
    required this.abstentionCorrect,
    required this.perType,
    required this.perQuestion,
  });

  final int totalQuestions;
  final int correct;

  /// Proporsi pertanyaan yang dijawab benar (0..1).
  final double accuracy;

  /// Benar khusus tipe abstention (jumlah).
  final int abstentionCorrect;
  final Map<String, double> perType;
  final List<Map<String, dynamic>> perQuestion;

  Map<String, dynamic> toJson() => {
        'total_questions': totalQuestions,
        'correct': correct,
        'accuracy': accuracy,
        'abstention_correct': abstentionCorrect,
        'per_type': perType,
        'per_question': perQuestion,
      };
}

/// Harness LongMemEval-style — murni deterministik, gate-able di CI.
class LongMemEval {
  const LongMemEval();

  /// Menjalankan [fixture] di atas [memory]; mengembalikan laporan
  /// akurasi per tipe. Kriteria benar:
  /// - abstention: tidak ada fakta valid yang ter-retrieve.
  /// - lainnya: semua [LongMemEvalQuestion.expectTerms] tercakup fakta
  ///   hasil retrieval DAN tidak ada [LongMemEvalQuestion.forbidTerms]
  ///   yang muncul (case-insensitive).
  Future<LongMemEvalReport> run(
    LongMemEvalMemory memory,
    LongMemEvalFixture fixture,
  ) async {
    final perTypeTotal = <String, int>{};
    final perTypeCorrect = <String, int>{};
    var correct = 0;
    var abstentionCorrect = 0;
    final perQuestion = <Map<String, dynamic>>[];

    for (final q in fixture.questions) {
      final at = q.queriedAt ?? fixture.lastSessionAt;
      final hits = memory.factsValidAt(at, query: q.question);
      final joined = hits.join('\n').toLowerCase();

      final type = q.type.name;
      perTypeTotal.update(type, (v) => v + 1, ifAbsent: () => 1);

      var ok = false;
      if (q.expectAbstain) {
        ok = hits.isEmpty;
        if (ok) abstentionCorrect++;
      } else {
        final hasAll =
            q.expectTerms.every((t) => joined.contains(t.toLowerCase()));
        final clean = q.forbidTerms
            .every((t) => !joined.contains(t.toLowerCase()));
        ok = hasAll && clean;
      }
      if (ok) {
        correct++;
        perTypeCorrect.update(type, (v) => v + 1, ifAbsent: () => 1);
      }
      perQuestion.add({
        'id': q.id,
        'type': type,
        'correct': ok,
        'hit_count': hits.length,
        if (q.description != null) 'description': q.description,
      });
    }

    final perType = <String, double>{
      for (final e in perTypeTotal.entries)
        e.key: (perTypeCorrect[e.key] ?? 0) / e.value,
    };

    return LongMemEvalReport(
      totalQuestions: fixture.questions.length,
      correct: correct,
      accuracy:
          fixture.questions.isEmpty ? 0 : correct / fixture.questions.length,
      abstentionCorrect: abstentionCorrect,
      perType: perType,
      perQuestion: perQuestion,
    );
  }
}
