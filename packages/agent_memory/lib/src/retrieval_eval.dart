import 'dart:math' as math;

class RetrievalEvalCase {
  const RetrievalEvalCase({
    required this.id,
    required this.query,
    required this.documents,
    required this.relevantDocIds,
  });

  final String id;
  final String query;
  final Map<String, String> documents;
  final List<String> relevantDocIds;
}

class RetrievalEvalHit {
  const RetrievalEvalHit({required this.id, required this.text});

  final String id;
  final String text;
}

class RetrievalEvalCaseResult {
  const RetrievalEvalCaseResult({
    required this.caseId,
    required this.rankedIds,
    required this.precisionAtK,
    required this.recallAtK,
    required this.mrr,
    required this.ndcgAtK,
    required this.combinedScore,
  });

  final String caseId;
  final List<String> rankedIds;
  final double precisionAtK;
  final double recallAtK;
  final double mrr;
  final double ndcgAtK;
  final double combinedScore;

  Map<String, dynamic> toJson() => {
    'case_id': caseId,
    'ranked_ids': rankedIds,
    'precision_at_k': precisionAtK,
    'recall_at_k': recallAtK,
    'mrr': mrr,
    'ndcg_at_k': ndcgAtK,
    'combined_score': combinedScore,
  };
}

class RetrievalEvalReport {
  const RetrievalEvalReport({
    required this.results,
    required this.precisionAtK,
    required this.recallAtK,
    required this.mrr,
    required this.ndcgAtK,
    required this.combinedScore,
  });

  final List<RetrievalEvalCaseResult> results;
  final double precisionAtK;
  final double recallAtK;
  final double mrr;
  final double ndcgAtK;
  final double combinedScore;

  Map<String, dynamic> toJson() => {
    'total_cases': results.length,
    'precision_at_k': precisionAtK,
    'recall_at_k': recallAtK,
    'mrr': mrr,
    'ndcg_at_k': ndcgAtK,
    'combined_score': combinedScore,
    'cases': [for (final result in results) result.toJson()],
  };
}

class RetrievalEvalWeights {
  const RetrievalEvalWeights({
    this.precision = 0.3,
    this.recall = 0.3,
    this.mrr = 0.2,
    this.ndcg = 0.2,
  });

  final double precision;
  final double recall;
  final double mrr;
  final double ndcg;

  double score({
    required double precisionAtK,
    required double recallAtK,
    required double mrrValue,
    required double ndcgAtK,
  }) =>
      precision * precisionAtK +
      recall * recallAtK +
      mrr * mrrValue +
      ndcg * ndcgAtK;
}

class RetrievalEvalHarness {
  const RetrievalEvalHarness({
    this.k = 4,
    this.weights = const RetrievalEvalWeights(),
  });

  final int k;
  final RetrievalEvalWeights weights;

  Future<RetrievalEvalReport> run(
    List<RetrievalEvalCase> cases, {
    Future<List<RetrievalEvalHit>> Function(RetrievalEvalCase caseValue, int k)?
    retrieve,
  }) async {
    final results = <RetrievalEvalCaseResult>[];
    for (final caseValue in cases) {
      final hits = retrieve == null
          ? _lexicalRetrieve(caseValue, k)
          : await retrieve(caseValue, k);
      final ranked = hits.take(k).map((hit) => hit.id).toList();
      results.add(_scoreCase(caseValue, ranked));
    }
    if (results.isEmpty) {
      return const RetrievalEvalReport(
        results: [],
        precisionAtK: 0,
        recallAtK: 0,
        mrr: 0,
        ndcgAtK: 0,
        combinedScore: 0,
      );
    }
    double mean(Iterable<double> values) =>
        values.fold(0.0, (sum, value) => sum + value) / results.length;
    final precision = mean(results.map((r) => r.precisionAtK));
    final recall = mean(results.map((r) => r.recallAtK));
    final mrr = mean(results.map((r) => r.mrr));
    final ndcg = mean(results.map((r) => r.ndcgAtK));
    return RetrievalEvalReport(
      results: results,
      precisionAtK: precision,
      recallAtK: recall,
      mrr: mrr,
      ndcgAtK: ndcg,
      combinedScore: weights.score(
        precisionAtK: precision,
        recallAtK: recall,
        mrrValue: mrr,
        ndcgAtK: ndcg,
      ),
    );
  }

  RetrievalEvalCaseResult _scoreCase(
    RetrievalEvalCase caseValue,
    List<String> ranked,
  ) {
    final relevant = caseValue.relevantDocIds.toSet();
    final abstentionCase = relevant.isEmpty;
    final hits = ranked.where(relevant.contains).length;
    final precision = abstentionCase
        ? (ranked.isEmpty ? 1.0 : 0.0)
        : ranked.isEmpty
        ? 0.0
        : hits / ranked.length;
    final recall = abstentionCase
        ? (ranked.isEmpty ? 1.0 : 0.0)
        : hits / relevant.length;
    var mrr = 0.0;
    if (abstentionCase) {
      mrr = ranked.isEmpty ? 1.0 : 0.0;
    } else {
      for (var i = 0; i < ranked.length; i++) {
        if (relevant.contains(ranked[i])) {
          mrr = 1 / (i + 1);
          break;
        }
      }
    }
    var dcg = 0.0;
    for (var i = 0; i < ranked.length; i++) {
      if (relevant.contains(ranked[i])) {
        dcg += 1 / (math.log(i + 2) / math.ln2);
      }
    }
    final idealLength = math.min(relevant.length, k);
    var idealDcg = 0.0;
    for (var i = 0; i < idealLength; i++) {
      idealDcg += 1 / (math.log(i + 2) / math.ln2);
    }
    final ndcg = abstentionCase
        ? (ranked.isEmpty ? 1.0 : 0.0)
        : idealDcg == 0
        ? 0.0
        : dcg / idealDcg;
    return RetrievalEvalCaseResult(
      caseId: caseValue.id,
      rankedIds: ranked,
      precisionAtK: precision,
      recallAtK: recall,
      mrr: mrr,
      ndcgAtK: ndcg,
      combinedScore: weights.score(
        precisionAtK: precision,
        recallAtK: recall,
        mrrValue: mrr,
        ndcgAtK: ndcg,
      ),
    );
  }

  List<RetrievalEvalHit> _lexicalRetrieve(
    RetrievalEvalCase caseValue,
    int limit,
  ) {
    final queryTokens = _tokens(caseValue.query).toSet();
    final scored =
        caseValue.documents.entries.map((entry) {
          final tokens = _tokens(entry.value).toSet();
          final overlap = queryTokens.intersection(tokens).length;
          return (
            entry: entry,
            score: queryTokens.isEmpty ? 0 : overlap / queryTokens.length,
          );
        }).toList()..sort((a, b) {
          final byScore = b.score.compareTo(a.score);
          return byScore != 0 ? byScore : a.entry.key.compareTo(b.entry.key);
        });
    return [
      for (final item in scored.take(limit))
        RetrievalEvalHit(id: item.entry.key, text: item.entry.value),
    ];
  }

  Iterable<String> _tokens(String text) sync* {
    for (final token in text.toLowerCase().split(RegExp(r'[^a-z0-9]+'))) {
      if (token.length >= 3) yield token;
    }
  }
}

const retrievalQualityEvalCorpus = <RetrievalEvalCase>[
  RetrievalEvalCase(
    id: 'web-original',
    query: 'bagaimana memori bi-temporal bekerja',
    documents: {
      'original': 'Memori bi-temporal menyimpan valid_from dan valid_until.',
      'duplicate': 'Memori bi-temporal menyimpan valid_from dan valid_until.',
      'other': 'Resep masakan harian.',
    },
    relevantDocIds: ['original'],
  ),
  RetrievalEvalCase(
    id: 'science-paper',
    query: 'recursive summarizing long term dialogue',
    documents: {
      'paper': 'Recursive Summarizing enables long-term dialogue memory.',
      'news': 'Berita olahraga akhir pekan.',
    },
    relevantDocIds: ['paper'],
  ),
  RetrievalEvalCase(
    id: 'memory-fact',
    query: 'di mana user tinggal',
    documents: {
      'fact': 'User tinggal di Bandung.',
      'web': 'Bandung adalah kota di Jawa Barat.',
    },
    relevantDocIds: ['fact'],
  ),
  RetrievalEvalCase(
    id: 'abstention',
    query: 'jumlah bintang pada malam ini',
    documents: {'weather': 'Prakiraan cuaca hari ini cerah.'},
    relevantDocIds: [],
  ),
];
