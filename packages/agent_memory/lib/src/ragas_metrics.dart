/// Metrik RAG gaya **Ragas** (arXiv 2309.15217, vibrantlabsai/ragas) —
/// deterministik, offline, tanpa LLM judge (docs/101).
///
/// Ragas asli menilai faithfulness/answer-relevancy lewat LLM judge;
/// Tiko memakai **proksi leksikal deterministik** agar angka baseline bisa
/// direplay dan digate di CI (konvensi EVAL-01/docs/65: tanpa LLM nyata,
/// tanpa jaringan, tanpa wall-clock). Batas jujur: proksi leksikal lebih
/// ketat daripada judge semantik — klaim yang diparafrase total tanpa
/// token sama bisa terbaca "tidak didukung" padahal semantik benar.
///
/// Empat metrik (0..1, semuanya fail-closed — input kosong bernilai 0.0):
/// - `faithfulness` — proporsi klaim jawaban yang didukung konteks.
/// - `answerRelevancy` — F1 leksikal antara pertanyaan dan jawaban.
/// - `contextPrecision` — average precision peringkat chunk relevan
///   (relevansi chunk = containment token ground-truth >= ambang).
/// - `contextRecall` — proporsi kalimat ground-truth yang teratribusi
///   ke konteks ter-retrieval.
library;

/// Set stopword konsisten dengan [SelfRagController._stopwords] (docs/68):
/// token fungsional Indonesia + Inggris dikecualikan dari penilaian.
const ragasStopwords = <String>{
  'yang', 'di', 'ke', 'dari', 'untuk', 'dan', 'atau', 'itu', 'dengan',
  'pada', 'adalah', 'juga', 'akan', 'tidak', 'bisa', 'apa', 'bagaimana',
  'the', 'a', 'an', 'of', 'to', 'and', 'or', 'is', 'are', 'in', 'on',
  'was', 'were', 'for', 'by', 'as', 'at', 'be', 'this', 'that', 'not',
};

/// Tokenisasi leksikal: lowercase, pecah non-alphanumerik, buang stopword
/// dan token terlalu pendek (< 3 char, konsisten pola kata-isi Tiko).
List<String> ragasTokens(String text) {
  final raw = text.toLowerCase().split(RegExp(r'[^a-z0-9]+'));
  return [
    for (final t in raw)
      if (t.length >= 3 && !ragasStopwords.contains(t)) t,
  ];
}

/// Pecah teks jadi kalimat kasar (batas `.`, `!`, `?`, `;`, baris baru) —
/// cukup untuk proksi klaim, bukan parser NLP penuh.
List<String> ragasSentences(String text) {
  final parts = text
      .split(RegExp(r'[.!?;\n]+'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  return parts.isEmpty && text.trim().isNotEmpty ? [text.trim()] : parts;
}

/// Containment: proporsi token [subset] yang muncul di token [superset]
/// (0..1; subset kosong → 0.0 fail-closed). Duplikat dihitung sekali (set).
double ragasContainment(Iterable<String> subset, Iterable<String> superset) {
  final sub = subset.toSet();
  if (sub.isEmpty) return 0.0;
  final sup = superset.toSet();
  var hits = 0;
  for (final t in sub) {
    if (sup.contains(t)) hits++;
  }
  return hits / sub.length;
}

/// Satu kasus ragas: pertanyaan, jawaban sistem, ground-truth, dan
/// konteks ter-retrieval (teks chunk berurutan per peringkat).
class RagasCase {
  const RagasCase({
    required this.question,
    required this.answer,
    required this.groundTruth,
    required this.contexts,
    this.description,
  });

  factory RagasCase.fromJson(Map<String, dynamic> json) => RagasCase(
        question: json['question'] as String? ?? '',
        answer: json['answer'] as String? ?? '',
        groundTruth: json['ground_truth'] as String? ?? '',
        contexts: [
          for (final v in json['contexts'] as List? ?? const [])
            if (v is String) v,
        ],
        description: json['description'] as String?,
      );

  final String question;
  final String answer;
  final String groundTruth;

  /// Chunk konteks ter-retrieval, berurutan dari peringkat terbaik.
  final List<String> contexts;
  final String? description;
}

/// Skor ragas satu kasus (semua 0..1).
class RagasScore {
  const RagasScore({
    required this.faithfulness,
    required this.answerRelevancy,
    required this.contextPrecision,
    required this.contextRecall,
  });

  /// Proporsi klaim jawaban yang didukung konteks (0..1). Klaim nol → 0.
  final double faithfulness;

  /// F1 leksikal pertanyaan ↔ jawaban (proksi relevansi jawaban).
  final double answerRelevancy;

  /// Average precision peringkat chunk relevan terhadap ground-truth.
  final double contextPrecision;

  /// Proporsi kalimat ground-truth teratribusi ke konteks.
  final double contextRecall;

  Map<String, dynamic> toJson() => {
        'faithfulness': faithfulness,
        'answer_relevancy': answerRelevancy,
        'context_precision': contextPrecision,
        'context_recall': contextRecall,
      };
}

/// Konfigurasi evaluator: ambang containment untuk klaim "didukung".
class RagasConfig {
  const RagasConfig({this.supportThreshold = 0.5});

  /// Kontainment token minimum agar klaim/kalimat dianggap didukung.
  final double supportThreshold;

  double get clamped =>
      supportThreshold < 0.1 ? 0.1 : (supportThreshold > 0.9 ? 0.9 : supportThreshold);
}

/// Evaluator metrik ragas deterministik (docs/101). Semua fungsi murni —
/// tanpa I/O, tanpa LLM, tanpa wall-clock, hasil replayable.
class RagasEvaluator {
  const RagasEvaluator({this.config = const RagasConfig()});

  final RagasConfig config;

  /// Nilai satu kasus (semua metrik 0..1, fail-closed).
  RagasScore score(RagasCase c) {
    final threshold = config.clamped;
    final contextTokens = ragasTokens(c.contexts.join(' '));
    final answerTokens = ragasTokens(c.answer);
    final questionTokens = ragasTokens(c.question);
    final gtTokens = ragasTokens(c.groundTruth);

    final faithfulness = _faithfulness(c.answer, contextTokens, threshold);
    final answerRelevancy = _answerRelevancy(questionTokens, answerTokens);
    final contextPrecision =
        _contextPrecision(c.contexts, gtTokens, threshold);
    final contextRecall = _contextRecall(c.groundTruth, contextTokens, threshold);
    return RagasScore(
      faithfulness: faithfulness,
      answerRelevancy: answerRelevancy,
      contextPrecision: contextPrecision,
      contextRecall: contextRecall,
    );
  }

  /// Faithfulness: setiap klaim (kalimat) jawaban didukung konteks bila
  /// containment token klaim di konteks >= ambang. Jawaban tanpa klaim
  /// bernilai token → 0.0 (fail-closed, tidak menghargai jawaban kosong).
  double _faithfulness(
    String answer,
    List<String> contextTokens,
    double threshold,
  ) {
    final claims = ragasSentences(answer)
        .map(ragasTokens)
        .where((t) => t.isNotEmpty)
        .toList();
    if (claims.isEmpty) return 0.0;
    var supported = 0;
    for (final claim in claims) {
      if (ragasContainment(claim, contextTokens) >= threshold) supported++;
    }
    return supported / claims.length;
  }

  /// Answer relevancy: F1 antara token pertanyaan dan token jawaban
  /// (proksi leksikal; paraphrase total tanpa token sama bernilai 0 —
  /// batas jujur di header library).
  double _answerRelevancy(
    List<String> questionTokens,
    List<String> answerTokens,
  ) {
    final q = questionTokens.toSet();
    final a = answerTokens.toSet();
    if (q.isEmpty || a.isEmpty) return 0.0;
    final overlap = q.intersection(a).length;
    if (overlap == 0) return 0.0;
    final precision = overlap / a.length;
    final recall = overlap / q.length;
    return 2 * precision * recall / (precision + recall);
  }

  /// Context precision (ragas `context_precision`): average precision —
  /// chunk pada peringkat ke-i relevan bila containment token
  /// ground-truth di chunk >= ambang; AP menghargai chunk relevan yang
  /// muncul di peringkat atas. Ground-truth kosong → 0.0 fail-closed.
  double _contextPrecision(
    List<String> contexts,
    List<String> gtTokens,
    double threshold,
  ) {
    if (gtTokens.isEmpty || contexts.isEmpty) return 0.0;
    final gt = gtTokens.toSet();
    var relevantSeen = 0;
    var apSum = 0.0;
    for (var i = 0; i < contexts.length; i++) {
      final chunkTokens = ragasTokens(contexts[i]);
      final containment = ragasContainment(gt, chunkTokens);
      if (containment >= threshold) {
        relevantSeen++;
        apSum += relevantSeen / (i + 1);
      }
    }
    if (relevantSeen == 0) return 0.0;
    return apSum / relevantSeen;
  }

  /// Context recall (ragas `context_recall`): proporsi kalimat
  /// ground-truth yang containment token-nya di konteks >= ambang.
  double _contextRecall(
    String groundTruth,
    List<String> contextTokens,
    double threshold,
  ) {
    final sentences = ragasSentences(groundTruth)
        .map(ragasTokens)
        .where((t) => t.isNotEmpty)
        .toList();
    if (sentences.isEmpty) return 0.0;
    var attributed = 0;
    for (final s in sentences) {
      if (ragasContainment(s, contextTokens) >= threshold) attributed++;
    }
    return attributed / sentences.length;
  }
}

/// Agregat rata-rata metrik ragas atas banyak kasus.
class RagasAggregate {
  const RagasAggregate({
    required this.cases,
    required this.faithfulness,
    required this.answerRelevancy,
    required this.contextPrecision,
    required this.contextRecall,
  });

  final int cases;
  final double faithfulness;
  final double answerRelevancy;
  final double contextPrecision;
  final double contextRecall;

  Map<String, dynamic> toJson() => {
        'cases': cases,
        'faithfulness': faithfulness,
        'answer_relevancy': answerRelevancy,
        'context_precision': contextPrecision,
        'context_recall': contextRecall,
      };

  static RagasAggregate? of(List<RagasScore> scores) {
    if (scores.isEmpty) return null;
    double mean(double Function(RagasScore) pick) {
      var sum = 0.0;
      for (final s in scores) {
        sum += pick(s);
      }
      return sum / scores.length;
    }

    return RagasAggregate(
      cases: scores.length,
      faithfulness: mean((s) => s.faithfulness),
      answerRelevancy: mean((s) => s.answerRelevancy),
      contextPrecision: mean((s) => s.contextPrecision),
      contextRecall: mean((s) => s.contextRecall),
    );
  }
}
