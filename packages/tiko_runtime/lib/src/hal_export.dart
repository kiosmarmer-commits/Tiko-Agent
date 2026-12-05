// Ekspor submission leaderboard publik gaya HAL (hal.io) / LiveCodeBench —
// docs/24 §4 "skor publik/independen". Publikasi angka ke leaderboard
// eksternal butuh aksi manusia; yang bisa diotomatisasi dari dalam repo:
// paket submission JSON yang jujur dan bisa direproduksi — setiap entri
// membawa provenance (harness, model, tanggal, self_reported: true)
// sehingga angka tidak pernah bisa dianggap independen sebelum divalidasi
// pihak luar. Grader tetap sederhana/transparan (anti reward-hacking).

part of 'tiko_runtime.dart';

/// Satu baris skor dalam submission leaderboard.
class LeaderboardEntry {
  const LeaderboardEntry({
    required this.benchmark,
    required this.metric,
    required this.score,
    this.n,
    this.notes,
  });

  /// Id benchmark publik-ish, mis. `gaia-style`, `tau2-style`,
  /// `livecodebench-style`. Suffix `-style` menegaskan ini harness
  /// internal, bukan benchmark resmi.
  final String benchmark;
  final String metric;

  /// Skor 0..100.
  final double score;
  final int? n;
  final String? notes;

  Map<String, dynamic> toJson() => {
        'benchmark': benchmark,
        'metric': metric,
        'score': score,
        if (n != null) 'n': n,
        if (notes != null) 'notes': notes,
        'self_reported': true,
      };
}

/// Bangun paket submission leaderboard. [model] wajib — submission tanpa
/// identitas model tidak bermakna. [provenance] bebas (commit, konfigurasi
/// runtime, dsb.).
Map<String, dynamic> buildLeaderboardSubmission({
  required String model,
  required List<LeaderboardEntry> entries,
  String harness = 'tiko-eval',
  DateTime? runAt,
  String? label,
  Map<String, dynamic> provenance = const {},
}) {
  final now = (runAt ?? DateTime.now()).toUtc();
  return {
    'format': 'leaderboard-submission',
    'version': 1,
    'model': model,
    'harness': harness,
    'run_at': now.toIso8601String(),
    if (label != null) 'label': label,
    'entries': entries.map((e) => e.toJson()).toList(),
    'provenance': {
      'independent': false,
      'reproducible_in_repo': true,
      ...provenance,
    },
  };
}

/// Konversi laporan [BenchmarkSuiteReport] ke entri leaderboard. Hanya
/// section yang benar-benar dijalankan yang masuk; nama benchmark memakai
/// suffix `-style` (jujur: harness internal, bukan benchmark resmi).
List<LeaderboardEntry> benchmarkSuiteToLeaderboardEntries(
  BenchmarkSuiteReport report,
) {
  final out = <LeaderboardEntry>[];
  if (report.swebenchScore != null) {
    out.add(LeaderboardEntry(
      benchmark: 'swebench-style',
      metric: 'resolved_rate',
      score: report.swebenchScore!,
      n: (report.swebench?['total'] as num?)?.toInt(),
      notes: 'subset replay deterministik, user terskrip',
    ));
  }
  final toolUse = report.toolUse;
  if (toolUse != null) {
    out.add(LeaderboardEntry(
      benchmark: 'apibank-style',
      metric: 'tool_precision_rate',
      score: toolUse.toolPrecisionRate * 100.0,
      n: toolUse.results.length,
    ));
  }
  final rag = report.rag;
  if (rag != null) {
    out.add(LeaderboardEntry(
      benchmark: 'rag-golden',
      metric: 'precision_at_k',
      score: rag.precisionAtK * 100.0,
    ));
    out.add(LeaderboardEntry(
      benchmark: 'rag-golden',
      metric: 'recall_at_k',
      score: rag.recallAtK * 100.0,
    ));
  }
  final gaia = report.gaiaScore;
  if (gaia != null) {
    out.add(LeaderboardEntry(
      benchmark: 'gaia-style',
      metric: 'exact_match',
      score: gaia,
      n: (report.gaia?['total'] as num?)?.toInt(),
      notes: 'grading exact-match ternormalisasi (aturan GAIA)',
    ));
  }
  final tau2 = report.tau2;
  if (tau2 != null) {
    final actionRate = (tau2['action_match_rate'] as num?)?.toDouble();
    if (actionRate != null) {
      out.add(LeaderboardEntry(
        benchmark: 'tau2-style',
        metric: 'action_match_rate',
        score: actionRate,
        n: (tau2['total'] as num?)?.toInt(),
        notes: (tau2['llm_simulator_cases'] as num? ?? 0) > 0
            ? 'user simulator LLM + grading deterministik'
            : 'user terskrip deterministik',
      ));
    }
    final answerRate = (tau2['answer_match_rate'] as num?)?.toDouble();
    if (answerRate != null) {
      out.add(LeaderboardEntry(
        benchmark: 'tau2-style',
        metric: 'answer_match_rate',
        score: answerRate,
      ));
    }
  }
  return out;
}

/// Konversi laporan codebench (`runCodebenchHarness`) ke entri leaderboard.
List<LeaderboardEntry> codebenchToLeaderboardEntries(
  Map<String, dynamic> report,
) {
  final score = (report['score'] as num?)?.toDouble();
  if (score == null) return const [];
  return [
    LeaderboardEntry(
      benchmark: 'livecodebench-style',
      metric: 'pass_rate',
      score: score,
      n: (report['total'] as num?)?.toInt(),
      notes: 'evaluasi eksekusi nyata + gerbang kontaminasi release_date',
    ),
  ];
}
