import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

import 'self_evolution.dart';

int _tmpSeq = 0;

/// F28 — kurikulum otomatis ala Voyager (arXiv 2305.16291): agent
/// mengusulkan sendiri tugas latihan di **frontier kemampuannya** — tidak
/// terlalu mudah (membosankan, tidak menghasilkan sinyal) dan tidak terlalu
/// sulit (gagal terus, tidak belajar).
///
/// Berbeda dengan [SkillCurriculum] (Fase 47) yang menjadwalkan skill lama
/// dari pass-rate benchmark, [FrontierCurriculum] **membangkitkan tugas
/// baru** secara deterministik (tanpa LLM) dari bukti empiris bandit
/// [SelfEvolutionEngine]:
/// - `recover`  — skill runtuh (mean < [collapseThreshold]): latihan dasar
///   untuk memulihkan kepercayaan diri metrik.
/// - `drill`    — skill di band tengah (0.2 ≤ mean < 0.8): latihan terarah
///   dengan kesulitan naik seiring mean (frontier sesungguhnya).
/// - `extension`— skill kuat (mean ≥ 0.8): tugas komposisi dengan skill kuat
///   lain — Voyager membangun tugas baru di atas skill yang telah dikuasai.
///
/// Kontrak fail-closed (konsisten F26/F27):
/// - Skill dengan sampel < [minSamples] tidak diusulkan apa pun — tanpa
///   bukti data, tidak ada tugas.
/// - Persist atomik best-effort; file korup → mulai kosong, tidak pernah
///   melempar.
/// - Tugas bukan eksekusi: hanya usulan berbasis bukti; hasil nyata tetap
///   lewat `recordTurn` engine.
class FrontierTask {
  FrontierTask({
    required this.id,
    required this.slug,
    required this.kind,
    required this.prompt,
    required this.difficulty,
    required this.createdAt,
    this.status = 'open',
    this.evidenceMean,
    this.evidenceSamples,
    this.partnerSlug,
  });

  factory FrontierTask.fromJson(Map<String, dynamic> json) => FrontierTask(
        id: json['id'] as String? ?? '',
        slug: json['slug'] as String? ?? '',
        kind: json['kind'] as String? ?? 'drill',
        prompt: json['prompt'] as String? ?? '',
        difficulty: json['difficulty'] is int
            ? (json['difficulty'] as int).clamp(0, 3)
            : 0,
        status: json['status'] as String? ?? 'open',
        evidenceMean: (json['evidence_mean'] as num?)?.toDouble(),
        evidenceSamples: json['evidence_samples'] as int?,
        partnerSlug: json['partner_slug'] as String?,
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? '')
                ?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );

  final String id;

  /// Skill sasaran tugas.
  final String slug;

  /// 'recover' | 'drill' | 'extension'.
  final String kind;

  /// Pernyataan tugas deterministik (Indonesian, tanpa LLM).
  final String prompt;

  /// 0..3 — naik seiring bukti kemampuan.
  final int difficulty;

  /// 'open' | 'passed' | 'failed'.
  String status;
  final double? evidenceMean;
  final int? evidenceSamples;

  /// Skill pasangan untuk tugas komposisi ('extension').
  final String? partnerSlug;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'slug': slug,
        'kind': kind,
        'prompt': prompt,
        'difficulty': difficulty,
        'status': status,
        'evidence_mean': evidenceMean,
        'evidence_samples': evidenceSamples,
        'partner_slug': partnerSlug,
        'created_at': createdAt.toUtc().toIso8601String(),
      };
}

/// Ambang band frontier — sama dengan kontrak quarantine (F26/F27) agar
/// satu bahasa metrik di seluruh self-evolution.
const double frontierCollapseThreshold = 0.2;
const double frontierMasteryThreshold = 0.8;

class FrontierCurriculum {
  FrontierCurriculum({
    required this.path,
    this.maxOpenTasks = 32,
    this.maxTasks = 256,
    this.minSamples = 3,
    this.emitEvent,
  });

  final String path;

  /// Cap tugas berstatus open — frontier tetap fokus.
  final int maxOpenTasks;

  /// Cap FIFO total tugas (arsip tidak tumbuh tak terbatas).
  final int maxTasks;
  final int minSamples;
  final void Function(String type, Map<String, dynamic> data)? emitEvent;

  final List<FrontierTask> _tasks = [];
  bool _loaded = false;

  List<FrontierTask> get tasks => List.unmodifiable(_tasks);
  List<FrontierTask> get openTasks =>
      _tasks.where((t) => t.status == 'open').toList();

  /// Muat dari disk (sekali). Korup/format salah → kosong, tidak melempar.
  void load() {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = File(path);
      if (!f.existsSync()) return;
      final json = jsonDecode(f.readAsStringSync());
      if (json is! Map<String, dynamic>) return;
      final list = json['tasks'];
      if (list is! List) return;
      for (final raw in list) {
        if (raw is! Map<String, dynamic>) continue;
        final t = FrontierTask.fromJson(raw);
        if (t.id.isEmpty || t.slug.isEmpty) continue;
        _tasks.add(t);
      }
    } catch (_) {
      _tasks.clear();
    }
  }

  /// Persist atomik (tmp + rename), best-effort — gagal disk tidak melempar.
  void save() {
    try {
      final f = File(path);
      if (!f.parent.existsSync()) f.parent.createSync(recursive: true);
      final tmp = File('${f.path}.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp');
      tmp.writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
        'schema': 'tiko-frontier-curriculum/1',
        'tasks': [for (final t in _tasks) t.toJson()],
      }));
      tmp.renameSync(f.path);
    } catch (_) {
      // Kurikulum frontier bukan sumber kebenaran; kegagalan persist diabaikan.
    }
  }

  /// Usulkan tugas frontier dari bukti empiris. Deterministik: urutan slug
  /// naik, pasangan komposisi dipilih mean tertinggi (tie-break slug asc).
  /// Skill tanpa cukup sampel tidak diusulkan (fail-closed).
  List<FrontierTask> propose({
    required Map<String, ({double mean, int count})> stats,
    Map<String, Skill>? skills,
    int limit = 5,
  }) {
    load();
    final slugs = stats.keys.toList()..sort();
    final proposed = <FrontierTask>[];
    for (final slug in slugs) {
      if (proposed.length >= limit) break;
      if (openTasks.length >= maxOpenTasks) break;
      final s = stats[slug]!;
      if (s.count < minSamples) continue;
      final openForSkill =
          openTasks.any((t) => t.slug == slug);
      if (openForSkill) continue;
      final meta = skills?[slug];
      final name = meta?.name ?? slug;
      final task = _taskFor(
        slug: slug,
        name: name,
        mean: s.mean,
        count: s.count,
        stats: stats,
        skills: skills,
      );
      if (task == null) continue;
      _tasks.add(task);
      while (_tasks.length > maxTasks) {
        _tasks.removeAt(0);
      }
      proposed.add(task);
      save();
      emitEvent?.call('curriculum.frontier_proposed', {
        'id': task.id,
        'slug': task.slug,
        'kind': task.kind,
        'difficulty': task.difficulty,
      });
    }
    return proposed;
  }

  /// Kemudahan dari band mean: makin tinggi mean, makin sulit tugas.
  /// Band drill 0.2..0.8 terbagi tiga: < 0.4 → 1, < 0.6 → 2, sisanya 3.
  static int _difficultyFromMean(double mean) {
    if (mean >= 0.6) return 3;
    if (mean >= 0.4) return 2;
    return 1;
  }

  FrontierTask? _taskFor({
    required String slug,
    required String name,
    required double mean,
    required int count,
    required Map<String, ({double mean, int count})> stats,
    Map<String, Skill>? skills,
  }) {
    if (mean < frontierCollapseThreshold) {
      return FrontierTask(
        id: _nextId(),
        slug: slug,
        kind: 'recover',
        prompt: 'Latihan dasar "$name": kerjakan tugas paling sederhana '
            'memakai skill ini dari awal hingga berhasil — reward rata-rata '
            '${mean.toStringAsFixed(2)} dari $count sampel terlalu rendah.',
        difficulty: 0,
        evidenceMean: mean,
        evidenceSamples: count,
        createdAt: DateTime.now().toUtc(),
      );
    }
    if (mean < frontierMasteryThreshold) {
      final difficulty = _difficultyFromMean(mean);
      return FrontierTask(
        id: _nextId(),
        slug: slug,
        kind: 'drill',
        prompt: 'Latihan terarah "$name" level $difficulty: kerjakan variasi '
            'tugas yang lebih menantang — bukti saat ini '
            '${mean.toStringAsFixed(2)} dari $count sampel, frontier '
            'kemampuan berada di sini.',
        difficulty: difficulty,
        evidenceMean: mean,
        evidenceSamples: count,
        createdAt: DateTime.now().toUtc(),
      );
    }
    final partner = _strongestPartner(slug, stats, skills);
    if (partner == null) {
      return FrontierTask(
        id: _nextId(),
        slug: slug,
        kind: 'drill',
        prompt: 'Latihan mahir "$name" level 3: kerjakan tugas penuh tanpa '
            'bantuan — skill sudah kuat (${mean.toStringAsFixed(2)} dari '
            '$count sampel), pertahankan dan perhalus.',
        difficulty: 3,
        evidenceMean: mean,
        evidenceSamples: count,
        createdAt: DateTime.now().toUtc(),
      );
    }
    final partnerMeta = skills?[partner];
    final partnerName = partnerMeta?.name ?? partner;
    return FrontierTask(
      id: _nextId(),
      slug: slug,
      kind: 'extension',
      prompt: 'Tugas komposisi: selesaikan pekerjaan dalam satu sesi yang '
          'menggabungkan skill "$name" dan "$partnerName" — keduanya kuat '
          '(${mean.toStringAsFixed(2)} / '
          '${stats[partner]!.mean.toStringAsFixed(2)}), waktu menguji '
          'integrasi.',
      difficulty: 3,
      evidenceMean: mean,
      evidenceSamples: count,
      partnerSlug: partner,
      createdAt: DateTime.now().toUtc(),
    );
  }

  /// Pasangan komposisi deterministik: skill kuat lain dengan mean
  /// tertinggi, tie-break slug asc; null bila tidak ada kandidat.
  String? _strongestPartner(
    String slug,
    Map<String, ({double mean, int count})> stats,
    Map<String, Skill>? skills,
  ) {
    String? best;
    double bestMean = frontierMasteryThreshold;
    for (final e in stats.entries) {
      if (e.key == slug) continue;
      if (e.value.count < minSamples) continue;
      if (e.value.mean >= bestMean) {
        if (best != null && bestMean == e.value.mean && best.compareTo(e.key) < 0) {
          continue;
        }
        best = e.key;
        bestMean = e.value.mean;
      }
    }
    return best;
  }

  String _nextId() {
    var maxId = 0;
    for (final t in _tasks) {
      final m = RegExp(r'^t(\d+)$').firstMatch(t.id);
      final n = m == null ? null : int.tryParse(m.group(1)!);
      if (n != null && n > maxId) maxId = n;
    }
    var next = maxId + 1;
    final ids = _tasks.map((t) => t.id).toSet();
    while (ids.contains('t$next')) {
      next++;
    }
    return 't$next';
  }

  /// Tugas terbuka berikutnya: recover dulu (metrik darurat), lalu difficulty
  /// asc, tie-break id asc — deterministik.
  FrontierTask? next() {
    load();
    final open = openTasks.toList()
      ..sort((a, b) {
        int rank(String kind) =>
            kind == 'recover' ? 0 : (kind == 'drill' ? 1 : 2);
        final byKind = rank(a.kind).compareTo(rank(b.kind));
        if (byKind != 0) return byKind;
        final byDiff = a.difficulty.compareTo(b.difficulty);
        if (byDiff != 0) return byDiff;
        final byId = int.tryParse(a.id.replaceFirst('t', '')) ?? 0;
        final bId = int.tryParse(b.id.replaceFirst('t', '')) ?? 0;
        return byId.compareTo(bId);
      });
    return open.isEmpty ? null : open.first;
  }

  /// Catat hasil pengerjaan tugas (bukti nyata tetap lewat recordTurn
  /// engine). Tugas tak dikenal/sudah tutup → false.
  bool recordOutcome(String taskId, {required bool passed}) {
    load();
    FrontierTask? task;
    for (final t in _tasks) {
      if (t.id == taskId) {
        task = t;
        break;
      }
    }
    if (task == null || task.status != 'open') return false;
    task.status = passed ? 'passed' : 'failed';
    save();
    emitEvent?.call('curriculum.frontier_outcome', {
      'id': task.id,
      'slug': task.slug,
      'kind': task.kind,
      'passed': passed,
    });
    return true;
  }

  /// Kemudahan: bangun peta bukti dari bandit engine dan usulkan tugas.
  /// Registry opsional untuk nama skill pada prompt — proposal murni dari
  /// metrik bandit (fail-closed: tanpa sampel cukup, tanpa usulan).
  List<FrontierTask> proposeFrom(
    SelfEvolutionEngine engine, {
    SkillRegistry? skills,
    int limit = 5,
  }) {
    final stats = <String, ({double mean, int count})>{
      for (final e in engine.bandits.entries)
        e.key: (mean: e.value.mean, count: e.value.count),
    };
    final meta = skills == null
        ? null
        : {for (final s in skills.all) s.slug: s};
    return propose(stats: stats, skills: meta, limit: limit);
  }

  /// Ringkasan untuk laporan/eval gate.
  Map<String, dynamic> report() {
    load();
    final byKind = <String, int>{};
    for (final t in _tasks) {
      byKind[t.kind] = (byKind[t.kind] ?? 0) + 1;
    }
    return {
      'total_tasks': _tasks.length,
      'open': openTasks.length,
      'by_kind': byKind,
      'next': next()?.toJson(),
    };
  }
}
