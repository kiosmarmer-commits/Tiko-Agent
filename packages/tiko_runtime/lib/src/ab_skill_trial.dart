// A/B skill trial (roadmap mandiri 2026-12, docs/15 §33) — uji terpasang
// kandidat vs skill incumbent pada tugas golden yang sama (interleaved,
// deterministik), melengkapi gerbang promosi SkillPromotionGate yang kini
// menilai kandidat secara isolasi tanpa pembanding incumbent. Keputusan
// fail-closed: promote hanya dengan bukti (rate kandidat > incumbent +
// minImprovement, sampel cukup); selain itu keep/inconclusive. Never-raises
// terhadap caller: error evaluator dihitung kegagalan run, bukan exception.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'event_bus.dart';

import 'package:agent_core/agent_core.dart';

/// Evaluator satu varian skill pada kumpulan tugas golden. Host menyediakan
/// implementasi terisolasi (pola [GoldenTaskEvaluator], lihat
/// `TikoRuntime.buildGoldenEvaluator`); varian dipindahkan lewat objek
/// [Skill] yang body-nya sudah diganti.
typedef AbVariantEvaluator = Future<List<GoldenResult>> Function(
  List<GoldenTask> tasks,
  Skill variant,
);

/// Gate opsional untuk loop perbaikan skill: return report bila uji A/B
/// punya data cukup untuk menilai, atau null bila tidak ada data golden
/// (loop perbaikan lanjut seperti biasa).
typedef AbSkillTrialGate = Future<AbTrialReport?> Function(
  Skill incumbent,
  String candidateBody,
);

/// Konfigurasi uji A/B skill. Semua batas ketat agar biaya terkendali.
class AbTrialConfig {
  const AbTrialConfig({
    this.minTasks = 3,
    this.maxTasks = 64,
    this.repeats = 1,
    this.minImprovement = 0.05,
    this.seed = 0,
  })  : assert(minTasks > 0),
        assert(maxTasks >= minTasks),
        assert(repeats >= 1 && repeats <= 5),
        assert(minImprovement >= 0 && minImprovement < 1);

  /// Sampel minimum per lengan (tugas x repeat); di bawah ini inconclusive.
  final int minTasks;

  /// Cap jumlah tugas golden per run.
  final int maxTasks;

  /// Pengulangan seluruh set tugas (1..5) untuk meredam noise.
  final int repeats;

  /// Kandidat hanya menang bila rate tertimbangnya lebih baik minimal ini.
  final double minImprovement;

  /// Seed acak deterministik untuk urutan tugas per putaran.
  final int seed;

  Map<String, dynamic> toJson() => {
        'min_tasks': minTasks,
        'max_tasks': maxTasks,
        'repeats': repeats,
        'min_improvement': minImprovement,
        'seed': seed,
      };
}

/// Hasil satu tugas pada satu lengan.
class AbTrialTaskResult {
  const AbTrialTaskResult({
    required this.taskId,
    required this.arm,
    required this.passed,
    required this.weight,
    this.detail = '',
  });

  final String taskId;
  final String arm;
  final bool passed;
  final double weight;
  final String detail;

  Map<String, dynamic> toJson() => {
        'task_id': taskId,
        'arm': arm,
        'passed': passed,
        'weight': weight,
        if (detail.isNotEmpty) 'detail': detail,
      };
}

/// Agregat satu lengan (incumbent atau kandidat).
class AbVariantStats {
  const AbVariantStats({
    required this.runs,
    required this.rawPassed,
    required this.weightTotal,
    required this.weightPassed,
  });

  final int runs;
  final int rawPassed;
  final double weightTotal;
  final double weightPassed;

  double get weightedRate =>
      weightTotal <= 0 ? 0.0 : (weightPassed / weightTotal).clamp(0.0, 1.0);

  Map<String, dynamic> toJson() => {
        'runs': runs,
        'raw_passed': rawPassed,
        'weight_total': weightTotal,
        'weight_passed': weightPassed,
        'weighted_rate': weightedRate,
      };

  static AbVariantStats fromJson(Map<String, dynamic> json) => AbVariantStats(
        runs: json['runs'] as int? ?? 0,
        rawPassed: json['raw_passed'] as int? ?? 0,
        weightTotal: (json['weight_total'] as num?)?.toDouble() ?? 0,
        weightPassed: (json['weight_passed'] as num?)?.toDouble() ?? 0,
      );
}

/// Laporan uji A/B satu skill — persist ke `data/ab_trials/<slug>.json`.
class AbTrialReport {
  const AbTrialReport({
    required this.slug,
    required this.verdict,
    required this.reason,
    required this.incumbent,
    required this.candidate,
    required this.tasks,
    required this.repeats,
    required this.createdAt,
    this.results = const [],
  });

  /// 'promote' | 'keep' | 'inconclusive'.
  final String slug;
  final String verdict;
  final String reason;
  final AbVariantStats incumbent;
  final AbVariantStats candidate;
  final int tasks;
  final int repeats;
  final DateTime createdAt;
  final List<AbTrialTaskResult> results;

  Map<String, dynamic> toJson() => {
        'slug': slug,
        'verdict': verdict,
        'reason': reason,
        'incumbent': incumbent.toJson(),
        'candidate': candidate.toJson(),
        'tasks': tasks,
        'repeats': repeats,
        'created_at': createdAt.toUtc().toIso8601String(),
        'results': [for (final r in results) r.toJson()],
      };

  static AbTrialReport fromJson(Map<String, dynamic> json) => AbTrialReport(
        slug: json['slug'] as String? ?? '',
        verdict: json['verdict'] as String? ?? 'inconclusive',
        reason: json['reason'] as String? ?? '',
        incumbent: AbVariantStats.fromJson(
          json['incumbent'] as Map<String, dynamic>? ?? const {},
        ),
        candidate: AbVariantStats.fromJson(
          json['candidate'] as Map<String, dynamic>? ?? const {},
        ),
        tasks: json['tasks'] as int? ?? 0,
        repeats: json['repeats'] as int? ?? 0,
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ??
            DateTime.now().toUtc(),
        results: [
          for (final r in json['results'] as List<dynamic>? ?? const [])
            if (r is Map<String, dynamic>)
              AbTrialTaskResult(
                taskId: r['task_id'] as String? ?? '',
                arm: r['arm'] as String? ?? '',
                passed: r['passed'] as bool? ?? false,
                weight: (r['weight'] as num?)?.toDouble() ?? 0,
                detail: r['detail'] as String? ?? '',
              ),
        ],
      );

  /// Simpan laporan (best-effort — kegagalan disk tidak pernah mematikan
  /// caller; direktori dibuat bila belum ada).
  void save(String path) {
    try {
      File(path).parent.createSync(recursive: true);
      File(path).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(toJson()),
        flush: true,
      );
    } catch (_) {
      // best-effort
    }
  }

  /// Muat laporan dari disk; null bila tidak ada/korup.
  static AbTrialReport? load(String path) {
    try {
      final raw = File(path).readAsStringSync();
      return AbTrialReport.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}

/// Harness uji A/B skill terpasang (interleaved). Kandidat = salinan skill
/// incumbent dengan body baru (versi + 1, status trial). Urutan lengan
/// berselang-seling per putaran dan urutan tugas diacak deterministik
/// (seed + putaran) untuk meredam bias posisi tanpa kehilangan replikasi.
class AbSkillTrial {
  const AbSkillTrial();

  Future<AbTrialReport> run({
    required Skill incumbent,
    required String candidateBody,
    required List<GoldenTask> tasks,
    required AbVariantEvaluator evaluator,
    AbTrialConfig config = const AbTrialConfig(),
    EventBus? events,
  }) async {
    final slug = incumbent.slug;
    var taskSet = List<GoldenTask>.of(tasks);
    if (taskSet.length > config.maxTasks) {
      taskSet = taskSet.sublist(0, config.maxTasks);
    }

    final candidate = Skill(
      slug: incumbent.slug,
      name: incumbent.name,
      description: incumbent.description,
      body: candidateBody,
      triggers: incumbent.triggers,
      tools: incumbent.tools,
      version: incumbent.version + 1,
      status: SkillStatus.trial,
      path: incumbent.path,
    );

    final results = <AbTrialTaskResult>[];
    var incRuns = 0;
    var incPassed = 0;
    var incWeightTotal = 0.0;
    var incWeightPassed = 0.0;
    var candRuns = 0;
    var candPassed = 0;
    var candWeightTotal = 0.0;
    var candWeightPassed = 0.0;

    for (var round = 0; round < config.repeats; round++) {
      final order = round.isEven
          ? const ['incumbent', 'candidate']
          : const ['candidate', 'incumbent'];
      final shuffled = List<GoldenTask>.of(taskSet);
      shuffled.shuffle(math.Random(config.seed + round));

      for (final arm in order) {
        for (final task in shuffled) {
          final variant =
              arm == 'incumbent' ? incumbent : candidate;
          List<GoldenResult> outcomes;
          try {
            outcomes = await evaluator([task], variant);
          } catch (e) {
            outcomes = [
              GoldenResult(
                taskId: task.id,
                passed: false,
                score: 0,
                detail: 'evaluator error: $e',
              ),
            ];
          }
          final outcome = outcomes.isEmpty
              ? GoldenResult(
                  taskId: task.id,
                  passed: false,
                  score: 0,
                  detail: 'evaluator tidak mengembalikan hasil',
                )
              : outcomes.first;
          final passed = outcome.passed;
          results.add(AbTrialTaskResult(
            taskId: task.id,
            arm: arm,
            passed: passed,
            weight: task.weight,
            detail: outcome.detail,
          ));
          if (arm == 'incumbent') {
            incRuns++;
            incWeightTotal += task.weight;
            if (passed) {
              incPassed++;
              incWeightPassed += task.weight;
            }
          } else {
            candRuns++;
            candWeightTotal += task.weight;
            if (passed) {
              candPassed++;
              candWeightPassed += task.weight;
            }
          }
        }
      }
    }

    final incStats = AbVariantStats(
      runs: incRuns,
      rawPassed: incPassed,
      weightTotal: incWeightTotal,
      weightPassed: incWeightPassed,
    );
    final candStats = AbVariantStats(
      runs: candRuns,
      rawPassed: candPassed,
      weightTotal: candWeightTotal,
      weightPassed: candWeightPassed,
    );

    String verdict;
    String reason;
    if (taskSet.isEmpty) {
      verdict = 'inconclusive';
      reason = 'tidak ada tugas golden untuk skill "$slug"';
    } else if (incStats.runs < config.minTasks ||
        candStats.runs < config.minTasks) {
      verdict = 'inconclusive';
      reason =
          'sampel kurang (minTasks=${config.minTasks}, incumbent=${incStats.runs}, kandidat=${candStats.runs})';
    } else if (candStats.weightedRate >
        incStats.weightedRate + config.minImprovement) {
      verdict = 'promote';
      reason =
          'kandidat lebih baik: ${(candStats.weightedRate * 100).toStringAsFixed(1)}% vs ${(incStats.weightedRate * 100).toStringAsFixed(1)}% (min improvement ${config.minImprovement})';
    } else if (candStats.weightedRate < incStats.weightedRate) {
      verdict = 'keep';
      reason =
          'kandidat lebih buruk: ${(candStats.weightedRate * 100).toStringAsFixed(1)}% vs ${(incStats.weightedRate * 100).toStringAsFixed(1)}%';
    } else {
      verdict = 'keep';
      reason =
          'tidak ada bukti perbaikan melewati ambang: ${(candStats.weightedRate * 100).toStringAsFixed(1)}% vs ${(incStats.weightedRate * 100).toStringAsFixed(1)}% (min improvement ${config.minImprovement})';
    }

    final report = AbTrialReport(
      slug: slug,
      verdict: verdict,
      reason: reason,
      incumbent: incStats,
      candidate: candStats,
      tasks: taskSet.length,
      repeats: config.repeats,
      createdAt: DateTime.now().toUtc(),
      results: results,
    );
    events?.emit('skill.ab_trial', {
      'slug': slug,
      'verdict': verdict,
      'incumbent_rate': incStats.weightedRate,
      'candidate_rate': candStats.weightedRate,
      'tasks': taskSet.length,
    });
    return report;
  }
}

/// Tool `ab_skill_trial` (docs/15 §33): jalankan uji A/B terpasang kandidat
/// vs incumbent pada tugas golden (dari file default atau inline YAML/JSON),
/// lalu laporkan verdict promote/keep/inconclusive. Tool TIDAK mengubah
/// skill — keputusan tetap di tangan gerbang promosi/operator. Bounded
/// (maks 64 tugas, repeats 1..5) dan fail-closed.
class AbSkillTrialTool extends Tool {
  AbSkillTrialTool({
    required this.runner,
    required this.defaultGoldenDir,
    required this.reportPath,
  });

  /// Runtime membungkus `runAbTrial`; test menyuntikkan stub.
  final Future<AbTrialReport> Function({
    required String slug,
    required String candidateBody,
    required List<GoldenTask> tasks,
    AbTrialConfig config,
  }) runner;

  final String defaultGoldenDir;
  final String reportPath;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'ab_skill_trial',
        description:
            'Uji A/B terpasang skill kandidat vs incumbent pada tugas golden '
            'yang sama (interleaved, deterministik). Argumen: slug, '
            'candidate_body, tasks (opsional, YAML/JSON tugas golden; tanpa '
            'ini memakai file golden per slug bila ada), repeats (1..5), '
            'min_improvement. Verdict: promote | keep | inconclusive — '
            'fail-closed, tanpa perubahan skill.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'slug': {'type': 'string'},
            'candidate_body': {'type': 'string'},
            'tasks': {'type': 'string'},
            'repeats': {'type': 'integer'},
            'min_improvement': {'type': 'number'},
          },
          'required': ['slug', 'candidate_body'],
        },
        risk: 'medium',
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    try {
      final slug = (args['slug'] as String?)?.trim() ?? '';
      final candidateBody = (args['candidate_body'] as String?) ?? '';
      if (slug.isEmpty || candidateBody.trim().isEmpty) {
        return const ToolResult(
          callId: '',
          content: 'slug dan candidate_body wajib diisi',
          isError: true,
        );
      }
      var tasks = <GoldenTask>[];
      final inline = args['tasks'];
      if (inline is String && inline.trim().isNotEmpty) {
        final tmp = File(
          '${Directory.systemTemp.createTempSync('ab-trial').path}/golden.yaml',
        );
        try {
          tmp.writeAsStringSync(inline, flush: true);
          tasks = loadGoldenYaml(tmp.path);
        } finally {
          try {
            tmp.parent.deleteSync(recursive: true);
          } catch (_) {
            // best-effort
          }
        }
      } else {
        final specific = File('$defaultGoldenDir/$slug.yaml');
        final general = File('$defaultGoldenDir/skills_smoke.yaml');
        if (specific.existsSync()) {
          tasks = loadGoldenYaml(specific.path);
        } else if (general.existsSync()) {
          tasks = loadGoldenYaml(general.path);
        }
      }
      if (tasks.isEmpty) {
        return ToolResult(
          callId: '',
          content:
              'Tidak ada tugas golden untuk "$slug". Berikan argumen "tasks" '
              'atau sediakan $defaultGoldenDir/$slug.yaml.',
          isError: true,
        );
      }
      final repeats = args['repeats'] is int ? args['repeats'] as int : 1;
      final minImprovement = args['min_improvement'] is num
          ? (args['min_improvement'] as num).toDouble()
          : 0.05;
      final report = await runner(
        slug: slug,
        candidateBody: candidateBody,
        tasks: tasks,
        config: AbTrialConfig(
          repeats: repeats.clamp(1, 5),
          minImprovement: minImprovement.clamp(0.0, 0.99),
        ),
      );
      report.save(reportPath);
      return ToolResult(
        callId: '',
        content:
            const JsonEncoder.withIndent('  ').convert(report.toJson()),
      );
    } catch (e) {
      return ToolResult(
        callId: '',
        content: 'ab_skill_trial gagal: $e',
        isError: true,
      );
    }
  }
}
