import 'dart:convert';
import 'dart:io';

int _tmpSeq = 0;

/// F26 — Arsip varian gaya DGM (Darwin Gödel Machine, arXiv 2505.22954)
/// untuk self-evolution Tiko.
///
/// DGM tidak memodifikasi agent secara destruktif: setiap varian agent
/// disimpan dalam **archive** bersama metrik empirisnya, sehingga proses
/// perbaikan dapat (a) memakai varian lama sebagai *stepping stone* —
/// evolusi non-greedy yang tidak terjebak optimum lokal, dan (b) pulih
/// dari regresi dengan menelusuri kembali varian unggul di arsip.
///
/// Di Tiko, unit modifikasi dirinya adalah **skill**: setiap perubahan
/// signifikan metrik (membaik/memburuk) dan setiap quarantine dari
/// [SelfEvolutionEngine] dicatat sebagai snapshot varian — append-only,
/// persist atomik, korup → mulai kosong (tidak pernah melempar).
///
/// Kontrak fail-closed:
/// - Load korup/reset hanya kehilangan arsip, bukan runtime.
/// - Persist best-effort; ledger trayektori tetap sumber kebenaran.
/// - [DgmVariantArchive.parentCandidate] menolak varian dengan sampel
///   kurang dari [minSamples] — keputusan hanya dari data empiris.
class DgmVariant {
  DgmVariant({
    required this.id,
    required this.slug,
    required this.meanReward,
    required this.samples,
    required this.reason,
    required this.createdAt,
    this.parentId,
    this.version,
    this.sha256,
    this.successRate,
    this.note,
    this.body,
  });

  factory DgmVariant.fromJson(Map<String, dynamic> json) => DgmVariant(
        id: json['id'] as String? ?? '',
        slug: json['slug'] as String? ?? '',
        meanReward: (json['mean_reward'] as num?)?.toDouble() ?? 0,
        samples: json['samples'] as int? ?? 0,
        reason: json['reason'] as String? ?? 'unknown',
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? '')
                ?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        parentId: json['parent_id'] as String?,
        version: json['version'] as int?,
        sha256: json['sha256'] as String?,
        successRate: (json['success_rate'] as num?)?.toDouble(),
        note: json['note'] as String?,
        body: json['body'] as String?,
      );

  final String id;
  final String slug;

  /// Id varian induk (lineage) — null = varian pertama untuk slug ini.
  final String? parentId;
  final int? version;

  /// Identitas konten skill saat snapshot (sha256 SKILL.md bila tersedia).
  final String? sha256;

  /// Rata-rata reward empiris (blended, konsisten dengan bandit engine).
  final double meanReward;
  final int samples;
  final double? successRate;

  /// 'initial' | 'improved' | 'regressed' | 'quarantined' | 'manual'.
  final String reason;
  final String? note;

  /// F27 — isi skill saat snapshot (dapat dipulihkan saat rollback).
  /// Null pada arsip lama (F26) — varian tanpa body tidak dapat dipulihkan.
  final String? body;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'slug': slug,
        'parent_id': parentId,
        'version': version,
        'sha256': sha256,
        'mean_reward': meanReward,
        'samples': samples,
        'success_rate': successRate,
        'reason': reason,
        'note': note,
        'body': body,
        'created_at': createdAt.toUtc().toIso8601String(),
      };
}

class DgmVariantArchive {
  DgmVariantArchive({
    required this.path,
    this.maxVariants = 256,
  });

  final String path;

  /// Cap FIFO varian tertua — arsip tidak tumbuh tak terbatas.
  final int maxVariants;

  final List<DgmVariant> _variants = [];
  bool _loaded = false;

  List<DgmVariant> get variants => List.unmodifiable(_variants);

  /// Muat arsip dari disk (sekali). File korup/format salah → arsip kosong.
  void load() {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = File(path);
      if (!f.existsSync()) return;
      final json = jsonDecode(f.readAsStringSync());
      if (json is! Map<String, dynamic>) return;
      final list = json['variants'];
      if (list is! List) return;
      for (final raw in list) {
        if (raw is! Map<String, dynamic>) continue;
        final v = DgmVariant.fromJson(raw);
        if (v.id.isEmpty || v.slug.isEmpty) continue;
        _variants.add(v);
      }
    } catch (_) {
      _variants.clear();
    }
  }

  /// Persist atomik (tmp + rename). Best-effort: gagal disk tidak melempar.
  void save() {
    try {
      final f = File(path);
      final dir = f.parent;
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final tmp = File('${f.path}.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp');
      tmp.writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
        'schema': 'tiko-dgm-variant-archive/1',
        'variants': [for (final v in _variants) v.toJson()],
      }));
      tmp.renameSync(f.path);
    } catch (_) {
      // Arsip adalah buku besar sekunder; kegagalan persist diabaikan.
    }
  }

  /// Rekam snapshot varian baru (append-only) + cap FIFO + persist.
  /// Id monotonic dari counter arsip — deterministik dan unik.
  DgmVariant record({
    required String slug,
    required double meanReward,
    required int samples,
    required String reason,
    String? parentId,
    int? version,
    String? sha256,
    double? successRate,
    String? note,
    String? body,
  }) {
    load();
    var maxId = 0;
    for (final v in _variants) {
      final m = RegExp(r'^v(\d+)$').firstMatch(v.id);
      final n = m == null ? null : int.tryParse(m.group(1)!);
      if (n != null && n > maxId) maxId = n;
    }
    var next = maxId + 1;
    final ids = _variants.map((v) => v.id).toSet();
    while (ids.contains('v$next')) {
      next++;
    }
    final v = DgmVariant(
      id: 'v$next',
      slug: slug,
      meanReward: meanReward,
      samples: samples,
      reason: reason,
      parentId: parentId,
      version: version,
      sha256: sha256,
      successRate: successRate,
      note: note,
      body: body,
      createdAt: DateTime.now().toUtc(),
    );
    _variants.add(v);
    while (_variants.length > maxVariants) {
      _variants.removeAt(0);
    }
    save();
    return v;
  }

  /// Riwayat snapshot satu skill (terbaru dulu).
  List<DgmVariant> history(String slug) => [
        for (final v in _variants.reversed)
          if (v.slug == slug) v,
      ];

  /// Varian aktif (snapshot terbaru) untuk [slug]; null bila belum pernah
  /// dicatat.
  DgmVariant? activeVariant(String slug) {
    for (final v in _variants.reversed) {
      if (v.slug == slug) return v;
    }
    return null;
  }

  /// Varian arsip terbaik untuk [slug] berdasarkan metrik empiris —
  /// *stepping stone* ala DGM untuk seleksi induk non-greedy. Null bila
  /// tidak ada yang lolos [minSamples].
  DgmVariant? bestArchived(
    String slug, {
    int minSamples = 3,
    String? excludeSha256,
  }) {
    DgmVariant? best;
    for (final v in _variants) {
      if (v.slug != slug || v.samples < minSamples) continue;
      if (excludeSha256 != null && v.sha256 == excludeSha256) continue;
      if (best == null || v.meanReward > best.meanReward) best = v;
    }
    return best;
  }

  /// Seleksi induk non-greedy: kembalikan varian arsip untuk [slug] yang
  /// secara empiris mengungguli [currentMean] (anti-regresi; fail-closed —
  /// tanpa bukti data lebih baik, arsip tidak merekomendasikan apa pun).
  DgmVariant? parentCandidate({
    required String slug,
    required double currentMean,
    int minSamples = 3,
    double minImprovement = 0.0,
    String? excludeSha256,
  }) {
    final best = bestArchived(
      slug,
      minSamples: minSamples,
      excludeSha256: excludeSha256,
    );
    if (best == null || best.meanReward <= currentMean + minImprovement) {
      return null;
    }
    return best;
  }

  /// Ringkasan arsip per slug untuk laporan/eval gate.
  Map<String, dynamic> report() => {
        'total_variants': _variants.length,
        'max_variants': maxVariants,
        'slugs': {
          for (final slug in _variants.map((v) => v.slug).toSet())
            slug: {
              'count': history(slug).length,
              'best_mean_reward':
                  bestArchived(slug)?.meanReward,
              'active_mean_reward': activeVariant(slug)?.meanReward,
            },
        },
      };
}
