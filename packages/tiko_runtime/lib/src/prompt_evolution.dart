/// Fase 50 — evolusi prompt reflektif (GEPA/AutoGuide-style).
///
/// Gap audit 2026-12: reward + judge sudah ada (self_evolution), tapi
/// belum ada mekanisme yang **memperbaiki prompt/guideline agent secara
/// otomatis** dari refleksi trajektori, lalu menguji kandidat terhadap
/// incumbent pada tugas golden sebelum diterapkan (fail-closed).
///
/// Alur satu siklus (mirip GEPA, tanpa RL):
/// 1. **Refleksi** — LLM menerima ringkasan kegagalan + fokus, dan mengusulkan
///    SATU guideline instruksi ringkas (teks murni, maks N kata).
/// 2. **Evaluasi A/B** — guideline incumbent vs kandidat diuji interleaved
///    pada tugas golden yang sama (evaluator ter-inject, deterministik).
/// 3. **Verdict fail-closed** — kandidat hanya dipromosikan bila
///    weighted-rate-nya lebih baik melewati `minImprovement`; selain itu
///    incumbent dipertahankan.
/// 4. **Ledger Pareto** — semua percobaan dicatat; guideline terbaik per
///    weighted-rate dipakai sebagai incumbent berikutnya.
///
/// Konvensi repo: never-raises terhadap caller, laporan jujur, event
/// telemetry bebas-konten, default off (panggilan LLM per siklus).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:agent_core/agent_core.dart';

import 'event_bus.dart';

/// Konfigurasi engine evolusi prompt.
class PromptEvolutionConfig {
  const PromptEvolutionConfig({
    this.enabled = false,
    this.repeats = 2,
    this.maxTasks = 12,
    this.minImprovement = 0.05,
    this.maxGuidelineChars = 1200,
    this.maxLedgerEntries = 50,
  })  : assert(repeats >= 1 && repeats <= 5),
        assert(maxTasks >= 1 && maxTasks <= 100),
        assert(minImprovement >= 0 && minImprovement <= 0.5),
        assert(maxGuidelineChars >= 100 && maxGuidelineChars <= 8000),
        assert(maxLedgerEntries >= 5 && maxLedgerEntries <= 500);

  /// Default off — satu siklus memanggil LLM + menjalankan eval nyata.
  final bool enabled;

  /// Pengulangan evaluasi interleaved per tugas (meredam fluktuasi).
  final int repeats;

  /// Batas jumlah tugas golden per siklus.
  final int maxTasks;

  /// Kenaikan weighted-rate minimum agar kandidat dipromosikan.
  final double minImprovement;

  /// Batas panjang teks guideline (incumbent maupun kandidat).
  final int maxGuidelineChars;

  /// Batas jumlah entri ledger yang disimpan.
  final int maxLedgerEntries;
}

/// Turn refleksi LLM — host menyuntikkan; balasan = teks guideline kandidat.
typedef GuidelineReflectTurn = Future<String?> Function(String prompt);

/// Evaluator varian guideline: jalankan tugas golden dengan [guideline]
/// yang di-inject ke prompt; guideline kosong = incumbent tanpa patch.
typedef PromptVariantEvaluator = Future<List<GoldenResult>> Function(
  List<GoldenTask> tasks,
  String guideline,
);

/// Satu percobaan siklus evolusi yang tercatat di ledger.
class PromptEvolutionLedgerEntry {
  const PromptEvolutionLedgerEntry({
    required this.id,
    required this.createdAt,
    required this.verdict,
    required this.incumbentRate,
    required this.candidateRate,
    required this.guidelinePreview,
    this.focus = '',
    this.note = '',
  });

  final String id;
  final DateTime createdAt;

  /// 'promote' | 'keep' | 'inconclusive' | 'error'.
  final String verdict;
  final double incumbentRate;
  final double candidateRate;

  /// Cuplikan guideline kandidat (terpotong, untuk audit tanpa konten user).
  final String guidelinePreview;
  final String focus;
  final String note;

  Map<String, dynamic> toJson() => {
        'id': id,
        'created_at': createdAt.toUtc().toIso8601String(),
        'verdict': verdict,
        'incumbent_rate': incumbentRate,
        'candidate_rate': candidateRate,
        'guideline_preview': guidelinePreview,
        if (focus.isNotEmpty) 'focus': focus,
        if (note.isNotEmpty) 'note': note,
      };

  static PromptEvolutionLedgerEntry fromJson(Map<String, dynamic> json) {
    final createdAt =
        DateTime.tryParse('${json['created_at'] ?? ''}')?.toUtc() ??
            DateTime.utc(0);
    return PromptEvolutionLedgerEntry(
      id: '${json['id'] ?? ''}',
      createdAt: createdAt,
      verdict: '${json['verdict'] ?? 'error'}',
      incumbentRate: (json['incumbent_rate'] as num?)?.toDouble() ?? 0,
      candidateRate: (json['candidate_rate'] as num?)?.toDouble() ?? 0,
      guidelinePreview: '${json['guideline_preview'] ?? ''}',
      focus: '${json['focus'] ?? ''}',
      note: '${json['note'] ?? ''}',
    );
  }
}

/// Laporan satu siklus evolusi prompt; serializable dan jujur.
class PromptEvolutionReport {
  const PromptEvolutionReport({
    required this.ok,
    required this.verdict,
    required this.incumbentRate,
    required this.candidateRate,
    required this.tasksRun,
    this.error,
    this.guideline,
  });

  final bool ok;

  /// 'promote' | 'keep' | 'inconclusive' | 'error'.
  final String verdict;
  final double incumbentRate;
  final double candidateRate;
  final int tasksRun;
  final String? error;

  /// Guideline kandidat bila verdict 'promote'.
  final String? guideline;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        'verdict': verdict,
        'incumbent_rate': incumbentRate,
        'candidate_rate': candidateRate,
        'tasks_run': tasksRun,
        if (error != null) 'error': error,
        if (guideline != null) 'guideline': guideline,
      };
}

/// Engine evolusi prompt: refleksi → A/B → verdict fail-closed → ledger.
class PromptEvolutionEngine {
  PromptEvolutionEngine({
    this.config = const PromptEvolutionConfig(),
    this.events,
    DateTime Function()? now,
    String? persistPath,
  })  : _now = now ?? (() => DateTime.now().toUtc()),
        _persistPath = persistPath {
    if (persistPath != null) load(persistPath);
  }

  final PromptEvolutionConfig config;
  final EventBus? events;
  final DateTime Function() _now;
  final String? _persistPath;

  /// Guideline aktif (incumbent) yang di-inject ke prompt agent.
  String? currentGuideline;

  final List<PromptEvolutionLedgerEntry> ledger = [];

  /// Guideline aktif (string kosong berarti tidak ada patch).
  String get activeGuideline => currentGuideline ?? '';

  /// Prompt refleksi: ringkasan kegagalan + fokus → guideline kandidat.
  String reflectionPrompt({
    required String focus,
    String? failureSummary,
    String? incumbent,
  }) {
    final inc = (incumbent == null || incumbent.trim().isEmpty)
        ? '(belum ada guideline — ini usulan pertama)'
        : incumbent;
    final fails = (failureSummary == null || failureSummary.trim().isEmpty)
        ? '(belum ada ringkasan kegagalan)'
        : failureSummary;
    return '''
Kamu adalah PROMPT EVOLVER. Tugas: merumuskan SATU guideline instruksi
ringkas (maks 120 kata, bahasa imperatif, tanpa contoh transkrip) yang
memperbaiki cara agent menyelesaikan tugas di bawah, berdasarkan pola
kegagalan yang diamati. Balas HANYA teks guideline — tanpa judul, tanpa
penjelasan, tanpa markdown blok kode.

Fokus: ${focus.trim().isEmpty ? '(umum)' : focus.trim()}

Guideline saat ini:
$inc

Pola kegagalan teramati:
$fails''';
  }

  /// Jalankan satu siklus. Tidak pernah throw; kegagalan apa pun →
  /// laporan `ok: false` dengan verdict 'error'/'inconclusive'.
  Future<PromptEvolutionReport> runCycle({
    required String focus,
    required List<GoldenTask> tasks,
    required GuidelineReflectTurn reflect,
    required PromptVariantEvaluator evaluate,
    String? failureSummary,
  }) async {
    final taskSet = List<GoldenTask>.of(tasks);
    if (taskSet.length > config.maxTasks) {
      taskSet.removeRange(config.maxTasks, taskSet.length);
    }
    if (taskSet.isEmpty) {
      return const PromptEvolutionReport(
        ok: false,
        verdict: 'inconclusive',
        incumbentRate: 0,
        candidateRate: 0,
        tasksRun: 0,
        error: 'tidak ada tugas golden untuk siklus evolusi',
      );
    }
    final incumbent = currentGuideline;
    String? candidate;
    try {
      final raw = await reflect(
        reflectionPrompt(
          focus: focus,
          failureSummary: failureSummary,
          incumbent: incumbent,
        ),
      );
      candidate = _sanitizeGuideline(raw);
    } catch (e) {
      return PromptEvolutionReport(
        ok: false,
        verdict: 'error',
        incumbentRate: 0,
        candidateRate: 0,
        tasksRun: 0,
        error: 'turn refleksi gagal: $e',
      );
    }
    if (candidate == null) {
      return const PromptEvolutionReport(
        ok: false,
        verdict: 'error',
        incumbentRate: 0,
        candidateRate: 0,
        tasksRun: 0,
        error: 'refleksi tidak menghasilkan guideline valid',
      );
    }

    var incRuns = 0;
    var incWeightTotal = 0.0;
    var incWeightPassed = 0.0;
    var candRuns = 0;
    var candWeightTotal = 0.0;
    var candWeightPassed = 0.0;
    for (var round = 0; round < config.repeats; round++) {
      final order = round.isEven
          ? const ['incumbent', 'candidate']
          : const ['candidate', 'incumbent'];
      final shuffled = List<GoldenTask>.of(taskSet)
        ..shuffle(math.Random(round));
      for (final arm in order) {
        final guideline = arm == 'incumbent' ? (incumbent ?? '') : candidate;
        final variantTasks = [
          for (final t in shuffled)
            GoldenTask(
              id: t.id,
              input: guideline.isEmpty
                  ? t.input
                  : '[PANDUAN]\n$guideline\n[/PANDUAN]\n\n${t.input}',
              allowedTools: t.allowedTools,
              mustCallTools: t.mustCallTools,
              answerContains: t.answerContains,
              answerRegex: t.answerRegex,
              weight: t.weight,
              category: t.category,
            ),
        ];
        List<GoldenResult> outcomes;
        try {
          outcomes = await evaluate(variantTasks, guideline);
        } catch (e) {
          outcomes = [
            GoldenResult(
              taskId: variantTasks.first.id,
              passed: false,
              score: 0,
              detail: 'evaluator error: $e',
            ),
          ];
        }
        final byId = {for (final r in outcomes) r.taskId: r};
        for (final t in variantTasks) {
          final passed = byId[t.id]?.passed ?? false;
          if (arm == 'incumbent') {
            incRuns++;
            incWeightTotal += t.weight;
            if (passed) incWeightPassed += t.weight;
          } else {
            candRuns++;
            candWeightTotal += t.weight;
            if (passed) candWeightPassed += t.weight;
          }
        }
      }
    }

    final incRate =
        incWeightTotal == 0 ? 0.0 : incWeightPassed / incWeightTotal;
    final candRate =
        candWeightTotal == 0 ? 0.0 : candWeightPassed / candWeightTotal;

    String verdict;
    if (incRuns < taskSet.length || candRuns < taskSet.length) {
      verdict = 'inconclusive';
    } else if (candRate > incRate + config.minImprovement) {
      verdict = 'promote';
      currentGuideline = candidate;
    } else {
      verdict = 'keep';
    }
    final report = PromptEvolutionReport(
      ok: verdict == 'promote',
      verdict: verdict,
      incumbentRate: incRate,
      candidateRate: candRate,
      tasksRun: incRuns + candRuns,
      guideline: verdict == 'promote' ? candidate : null,
    );
    _appendLedger(
      PromptEvolutionLedgerEntry(
        id: 'pe-${_now().millisecondsSinceEpoch}',
        createdAt: _now(),
        verdict: verdict,
        incumbentRate: incRate,
        candidateRate: candRate,
        guidelinePreview: _preview(candidate),
        focus: focus.trim(),
      ),
    );
    _persist();
    events?.emit('prompt_evolution.cycle', {
      'verdict': verdict,
      'incumbent_rate': incRate,
      'candidate_rate': candRate,
    });
    return report;
  }

  String? _sanitizeGuideline(String? raw) {
    var text = (raw ?? '').trim();
    final fence = RegExp(r'```(?:[a-z]*)\s*(.*?)```', dotAll: true);
    final m = fence.firstMatch(text);
    if (m != null) text = m.group(1)!.trim();
    if (text.isEmpty) return null;
    if (text.length > config.maxGuidelineChars) {
      text = text.substring(0, config.maxGuidelineChars);
    }
    return text;
  }

  String _preview(String guideline) {
    final oneLine = guideline.replaceAll('\n', ' ').trim();
    return oneLine.length <= 120 ? oneLine : '${oneLine.substring(0, 120)}…';
  }

  void _appendLedger(PromptEvolutionLedgerEntry entry) {
    ledger.add(entry);
    if (ledger.length > config.maxLedgerEntries) {
      ledger.removeRange(0, ledger.length - config.maxLedgerEntries);
    }
  }

  /// Entri ledger terbaik per candidate-rate (front Pareto sederhana).
  PromptEvolutionLedgerEntry? get bestEntry {
    if (ledger.isEmpty) return null;
    PromptEvolutionLedgerEntry best = ledger.first;
    for (final e in ledger.skip(1)) {
      if (e.candidateRate > best.candidateRate) best = e;
    }
    return best;
  }

  Map<String, dynamic> toJson() => {
        'current_guideline': currentGuideline,
        'ledger': [for (final e in ledger) e.toJson()],
      };

  void _persist() {
    final path = _persistPath;
    if (path == null) return;
    try {
      final f = File(path);
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(toJson()),
        flush: true,
      );
    } catch (_) {
      // best-effort: kegagalan disk tidak pernah mematikan caller.
    }
  }

  /// Muat ledger + guideline dari disk; korup → mulai kosong (never-raises).
  void load(String path) {
    try {
      final raw = File(path).readAsStringSync();
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final g = json['current_guideline'];
      currentGuideline = g is String && g.trim().isNotEmpty ? g : null;
      ledger
        ..clear()
        ..addAll([
          for (final e in (json['ledger'] as List? ?? const <dynamic>[]))
            if (e is Map<String, dynamic>) PromptEvolutionLedgerEntry.fromJson(e),
        ]);
    } catch (_) {
      // korup/kosong → mulai kosong, jangan pernah melempar.
    }
  }
}

/// Tool `prompt_evolve` — jalankan satu siklus evolusi prompt dari agent.
/// Terdaftar hanya bila config `prompt_evolution.enabled` (panggilan LLM +
/// eval nyata per siklus); risk high, never-raises.
class PromptEvolveTool implements Tool {
  PromptEvolveTool({
    required this.runCycle,
    required this.status,
  });

  /// Jalankan siklus; hasil JSON laporan. Error apa pun → isError true.
  final Future<Map<String, dynamic>> Function(
    String focus,
    String? failureSummary,
  ) runCycle;

  /// Status guideline aktif + ledger ringkas.
  final Map<String, dynamic> Function() status;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'prompt_evolve',
        description:
            'Evolusi prompt reflektif: refleksikan pola kegagalan terkini, '
            'usulkan guideline baru, uji A/B terhadap guideline incumbent '
            'pada tugas golden, dan promosikan HANYA bila terbukti lebih '
            'baik. Gunakan setelah beberapa kegagalan serupa atau diminta '
            'user untuk self-improvement.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'focus': {
              'type': 'string',
              'description': 'Fokus perbaikan (mis. "tool selection", '
                  '"jawaban database").',
            },
            'failure_summary': {
              'type': 'string',
              'description':
                  'Ringkasan kegagalan teramati (opsional; kosong berarti '
                  'pakai ringkasan otomatis).',
            },
          },
          'required': ['focus'],
        },
        risk: 'high',
        timeoutSec: 600,
        maxOutputChars: 20000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final focus = (args['focus'] as String?)?.trim() ?? '';
    if (focus.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'focus wajib: area yang ingin diperbaiki guidelinenya.',
        isError: true,
      );
    }
    final failureSummary = (args['failure_summary'] as String?)?.trim();
    try {
      final report = await runCycle(
        focus,
        failureSummary == null || failureSummary.isEmpty
            ? null
            : failureSummary,
      );
      return ToolResult(
        callId: '',
        content: const JsonEncoder.withIndent('  ').convert({
          ...report,
          'status': status(),
        }),
        isError: report['ok'] != true,
      );
    } catch (e) {
      return ToolResult(
        callId: '',
        content: 'prompt_evolve gagal dijalankan: $e',
        isError: true,
      );
    }
  }
}
