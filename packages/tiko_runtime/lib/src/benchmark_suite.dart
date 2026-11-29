// Benchmark internal (docs/19 §5 item 5) — aggregator laporan gabungan
// SWE-bench subset + tool-use (API-Bank) + RAG golden Q&A.
//
// Konvensi repo: TIDAK menduplikasi harness yang sudah ada. Tiap section
// memakai infrastruktur existing:
//  - SWE-bench subset : `runSwebenchReplay` (benchmark_replay.dart, S20-B).
//  - Tool-use         : `ApiBankAdapter` + `EvalHarness` (agent_core).
//  - RAG golden Q&A   : `RagBenchmarkFixture` + `RagBenchmark` (agent_memory).
//
// Semua section opsional; minimal satu dataset wajib. Kesalahan per-section
// dicatat di laporan (fail-soft) tanpa menggagalkan section lain. Harness ini
// sengaja TIDAK didaftarkan sebagai tool LLM: menjalankan benchmark dari
// dalam turn memanggil `chatWithStatus` bersarang pada SessionLock yang
// tidak re-entrant (keputusan desain yang sama dengan PlanExecuteOrchestrator
// — lihat agent_core/src/orchestrator.dart). Entry point: CLI `tiko eval suite`.

part of 'tiko_runtime.dart';

/// Konfigurasi suite benchmark. Tiap path opsional; minimal satu diisi.
class BenchmarkSuiteConfig {
  const BenchmarkSuiteConfig({
    this.label = 'benchmark',
    this.swebenchDatasetPath,
    this.swebenchLimit = 50,
    this.swebenchRepo,
    this.apibankJsonlPath,
    this.ragFixturePath,
    this.ragK = 4,
  })  : assert(swebenchLimit >= 1 && swebenchLimit <= 200),
        assert(ragK >= 1 && ragK <= 20);

  final String label;

  /// Dataset SWE-bench JSONL (format resmi: `instance_id`,
  /// `problem_statement`, `repo`). Fixture mini in-repo untuk regresi CI;
  /// dataset asli bisa dimuat bila pengguna memilikinya.
  final String? swebenchDatasetPath;
  final int swebenchLimit;
  final String? swebenchRepo;

  /// JSONL skema API-Bank (`query`/`api_docs`/`expected_calls`).
  final String? apibankJsonlPath;

  /// Fixture RAG JSON (`documents` + `cases` berlabel) — sama dengan
  /// fixture EVAL-01 agent_memory.
  final String? ragFixturePath;
  final int ragK;

  bool get hasAnySection =>
      swebenchDatasetPath != null ||
      apibankJsonlPath != null ||
      ragFixturePath != null;
}

/// Laporan gabungan ketiga section benchmark, dengan ekspor JSON + Markdown.
class BenchmarkSuiteReport {
  BenchmarkSuiteReport({
    required this.label,
    required DateTime runAt,
    this.swebench,
    this.swebenchError,
    this.toolUse,
    this.toolUseError,
    this.rag,
    this.ragError,
  }) : runAt = runAt.toUtc();

  final String label;
  final DateTime runAt;

  /// Gate report SWE-bench (bentuk `runEvalGate`: entries/score/gate_passed).
  final Map<String, dynamic>? swebench;
  final String? swebenchError;

  /// Report EvalHarness section tool-use (kind tool_precision).
  final EvalReport? toolUse;
  final String? toolUseError;

  /// Report RagBenchmark (precision/recall@k + evidence gate).
  final RagBenchmarkReport? rag;
  final String? ragError;

  List<String> get sectionsRun => [
        if (swebench != null) 'swebench',
        if (toolUse != null) 'tool_use',
        if (rag != null) 'rag_golden',
      ];

  Map<String, String> get errors => {
        if (swebenchError != null) 'swebench': swebenchError!,
        if (toolUseError != null) 'tool_use': toolUseError!,
        if (ragError != null) 'rag_golden': ragError!,
      };

  /// Skor SWE-bench subset (0..100, dari gate).
  double? get swebenchScore {
    final s = swebench;
    if (s == null) return null;
    final v = s['score'];
    return v is num ? v.toDouble() : null;
  }

  Map<String, dynamic> toJson() => {
        'label': label,
        'run_at': runAt.toIso8601String(),
        'scenario': 'benchmark-suite',
        'sections_run': sectionsRun,
        'summary': {
          if (swebenchScore != null) 'swebench_score': swebenchScore,
          if (toolUse != null)
            'tool_precision_rate': toolUse!.toolPrecisionRate,
          if (toolUse != null) 'tool_use_cases': toolUse!.results.length,
          if (rag != null) 'rag_precision_at_k': rag!.precisionAtK,
          if (rag != null) 'rag_recall_at_k': rag!.recallAtK,
          if (rag != null) 'rag_gate_accepted_relevant': rag!.gateAcceptedRelevant,
          if (rag != null)
            'rag_gate_rejected_distractor': rag!.gateRejectedDistractor,
        },
        if (swebench != null) 'swebench': swebench,
        if (toolUse != null) 'tool_use': toolUse!.toJson(),
        if (rag != null) 'rag_golden': rag!.toJson(),
        if (errors.isNotEmpty)
          'errors': {for (final e in errors.entries) e.key: e.value},
      };

  String toMarkdown() {
    final b = StringBuffer('# Benchmark suite — $label\n\n');
    b.writeln('Dihasilkan: ${runAt.toIso8601String()}\n');
    b.writeln('Section dijalankan: ${sectionsRun.join(', ')}\n');
    if (swebench != null) {
      final s = swebench!;
      b.writeln('## SWE-bench subset\n');
      b.writeln('- Dataset total/passed/failed: '
          '${s['total']}/${s['passed']}/${s['failed']}');
      b.writeln('- Skor: ${s['score']} | gate_passed: ${s['gate_passed']}\n');
      final entries = s['entries'] as List<dynamic>? ?? const [];
      if (entries.isNotEmpty) {
        b.writeln('| task | passed | reasons |');
        b.writeln('|---|---|---|');
        for (final e in entries) {
          if (e is! Map<String, dynamic>) continue;
          final reasons = (e['reasons'] as List<dynamic>? ?? const [])
              .join('; ')
              .replaceAll('|', '\\|');
          b.writeln('| ${e['task_id']} | ${e['passed']} | $reasons |');
        }
        b.writeln();
      }
    }
    if (toolUse != null) {
      final t = toolUse!;
      b.writeln('## Tool-use (API-Bank)\n');
      b.writeln('- Kasus: ${t.results.length}');
      b.writeln('- tool_precision_rate: ${t.toolPrecisionRate}');
      b.writeln('- tool_error_rate: ${t.toolErrorRate}');
      b.writeln('- total tokens: ${t.totalTokens} | '
          'rata-rata latency: ${t.avgLatencyMs.toStringAsFixed(0)} ms\n');
      b.writeln('| kasus | passed | alasan |');
      b.writeln('|---|---|---|');
      for (final r in t.results) {
        final reason = (r.failureReason ?? '').replaceAll('|', '\\|');
        b.writeln('| ${r.caseId} | ${r.passed} | $reason |');
      }
      b.writeln();
    }
    if (rag != null) {
      final r = rag!;
      b.writeln('## RAG golden Q&A\n');
      b.writeln('- Kasus: ${r.totalCases} '
          '(relevan ${r.relevantCases}, distraktor ${r.distractorCases})');
      b.writeln('- precision@k: ${r.precisionAtK} | recall@k: ${r.recallAtK}');
      b.writeln('- gate terima relevan: ${r.gateAcceptedRelevant} | '
          'gate tolak distraktor: ${r.gateRejectedDistractor}\n');
    }
    final errs = errors;
    if (errs.isNotEmpty) {
      b.writeln('## Error per-section\n');
      for (final e in errs.entries) {
        b.writeln('- **${e.key}**: ${e.value}');
      }
      b.writeln();
    }
    return b.toString();
  }
}

/// Aggregator benchmark gabungan (docs/19 §5 item 5). Menjalankan ketiga
/// section secara berurutan di atas [TikoRuntime] yang sama dan menggabungkan
/// hasilnya. Tidak pernah throw untuk kesalahan per-section (fail-soft,
/// tercatat di `errors`); hanya throw [ArgumentError] bila tidak ada section
/// yang bisa dijalankan sama sekali.
class BenchmarkSuite {
  const BenchmarkSuite();

  Future<BenchmarkSuiteReport> run(
    TikoRuntime rt,
    BenchmarkSuiteConfig config,
  ) async {
    if (!config.hasAnySection) {
      throw ArgumentError(
          'benchmark suite butuh minimal satu dataset: --swebench, '
          '--apibank, atau --rag');
    }

    Map<String, dynamic>? swebench;
    String? swebenchError;
    EvalReport? toolUse;
    String? toolUseError;
    RagBenchmarkReport? rag;
    String? ragError;

    if (config.swebenchDatasetPath != null) {
      try {
        swebench = await runSwebenchReplay(
          rt,
          datasetPath: config.swebenchDatasetPath!,
          limit: config.swebenchLimit,
          subsetRepo: config.swebenchRepo,
          channel: 'benchmark-swebench',
        );
      } catch (e) {
        swebenchError = '$e';
      }
    }

    if (config.apibankJsonlPath != null) {
      try {
        final content = File(config.apibankJsonlPath!).readAsStringSync();
        final cases = const ApiBankAdapter().fromJsonl(content);
        if (cases.isEmpty) {
          throw ArgumentError(
              'tidak ada kasus API-Bank valid di ${config.apibankJsonlPath}');
        }
        toolUse = await EvalHarness(
          runner: (c) async {
            final sw = Stopwatch()..start();
            final outcome = await rt.chatWithStatus(
              c.prompt,
              sessionId: 'benchmark:tooluse:${c.id}',
              channel: 'benchmark-tooluse',
              userKey: 'eval',
            );
            sw.stop();
            return EvalTurnResult(
              text: outcome.text,
              success: outcome.success,
              tokensUsed: outcome.tokensUsed,
              latencyMs: sw.elapsedMilliseconds,
              toolCalls: outcome.toolCallTraces,
            );
          },
        ).run(cases, label: 'tooluse:${config.label}');
      } catch (e) {
        toolUseError = '$e';
      }
    }

    if (config.ragFixturePath != null) {
      try {
        final fixture = RagBenchmarkFixture.fromFile(config.ragFixturePath!);
        final ftsPath = p.join(
          rt.dataDir,
          'benchmark_rag_fts_${DateTime.now().millisecondsSinceEpoch}.json',
        );
        final pipeline = RagPipeline(
          dense: BruteForceVectorIndex(),
          lexical: FtsIndex(ftsPath),
        );
        for (final e in fixture.documents.entries) {
          await pipeline.ingest(e.key, e.value);
        }
        rag = await RagBenchmark(k: config.ragK).run(pipeline, fixture.cases);
      } catch (e) {
        ragError = '$e';
      }
    }

    if (swebench == null && toolUse == null && rag == null) {
      throw ArgumentError(
          'benchmark suite gagal menjalankan semua section: '
          'swebench=${swebenchError ?? '-'}, '
          'tool_use=${toolUseError ?? '-'}, '
          'rag_golden=${ragError ?? '-'}');
    }

    return BenchmarkSuiteReport(
      label: config.label,
      runAt: DateTime.now(),
      swebench: swebench,
      swebenchError: swebenchError,
      toolUse: toolUse,
      toolUseError: toolUseError,
      rag: rag,
      ragError: ragError,
    );
  }
}

/// T3 (docs/21 §5) — gerbang regresi pasca-training untuk `eval suite`:
/// bandingkan ringkasan metrik laporan suite sekarang vs baseline. Metrik
/// yang dibandingkan: `swebench_score`, `tool_precision_rate`,
/// `rag_precision_at_k`, `rag_recall_at_k`. Gate gagal bila ada metrik
/// yang turun (delta < 0) ATAU section baseline yang hilang di laporan
/// sekarang (tidak bisa diverifikasi = gagal, konsisten fail-closed).
Map<String, dynamic> compareSuiteReports({
  required Map<String, dynamic> current,
  required Map<String, dynamic> baseline,
}) {
  const metrics = [
    'swebench_score',
    'tool_precision_rate',
    'rag_precision_at_k',
    'rag_recall_at_k',
  ];
  final curSummary =
      (current['summary'] as Map<String, dynamic>? ?? const {}).cast<String, dynamic>();
  final baseSummary =
      (baseline['summary'] as Map<String, dynamic>? ?? const {}).cast<String, dynamic>();

  final rows = <Map<String, dynamic>>[];
  final regressed = <String>[];
  final improved = <String>[];
  for (final metric in metrics) {
    final b = (baseSummary[metric] as num?)?.toDouble();
    final c = (curSummary[metric] as num?)?.toDouble();
    if (b == null && c == null) continue;
    rows.add({
      'metric': metric,
      'baseline': b,
      'current': c,
      'delta': (b != null && c != null) ? c - b : null,
    });
    if (b != null && c != null) {
      if (c < b) {
        regressed.add(metric);
      } else if (c > b) {
        improved.add(metric);
      }
    }
  }

  final baseSections = (baseline['sections_run'] as List<dynamic>? ?? const [])
      .map((s) => s.toString())
      .toSet();
  final curSections = (current['sections_run'] as List<dynamic>? ?? const [])
      .map((s) => s.toString())
      .toSet();
  final missing = baseSections.difference(curSections).toList()..sort();

  return {
    'baseline_label': baseline['label']?.toString() ?? '',
    'baseline_run_at': baseline['run_at']?.toString() ?? '',
    'metrics': rows,
    'regressed': regressed,
    'improved': improved,
    'missing_sections': missing,
    'gate_passed': regressed.isEmpty && missing.isEmpty,
  };
}
