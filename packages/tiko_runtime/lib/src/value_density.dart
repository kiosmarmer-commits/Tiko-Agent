/// Fase 53 — S8 value-density memory eviction (docs/33 §5): skor item
/// memori dari *dampak* retrieval terhadap outcome turn (surfaced→turn
/// sukses / surfaced→turn gagal / tak-surfaced), evict berdasarkan
/// usefulness terbukti — bukan frekuensi akses semata.
///
/// Telemetri baru "retrieval mengubah keputusan" dimodelkan jujur sebagai
/// proksi: entri yang di-surface ke system prompt pada turn yang berakhir
/// sukses dihitung berdampak positif; pada turn gagal, berdampak negatif.
/// Ini bukan bukti kausal penuh — batasan dicatat eksplisit di docs/33.
///
/// Kontrak deterministik:
/// - Eviction hanya menyentuh entri dengan sampel >= [minSamples] dan
///   usefulness di bawah [floor]; entri krusial (importance tinggi /
///   tag `crucial`) diganti pointer, bukan dihapus diam-diam.
/// - Per-pass cap [maxEvictPerPass]; never-raises (best-effort di pemanggil).
library;

import 'package:agent_memory/agent_memory.dart';

class ValueDensityReport {
  const ValueDensityReport({
    required this.evicted,
    required this.pointers,
  });

  final int evicted;
  final int pointers;

  Map<String, dynamic> toJson() => {
        'evicted': evicted,
        'pointers': pointers,
      };
}

class _ValueStat {
  int surfacedTurns = 0;
  int successTurns = 0;
  int failTurns = 0;
}

class ValueDensityLedger {
  ValueDensityLedger({
    this.minSamples = 3,
    this.floor = 0.25,
    this.maxEvictPerPass = 8,
    this.maxTrackedEntries = 512,
  });

  /// Sampel turn minimum sebelum entri boleh dievaluasi untuk eviksi.
  final int minSamples;

  /// Usefulness di bawah nilai ini (dengan sampel cukup) = kandidat evict.
  final double floor;

  /// Cap eviksi per pass (eviction bertahap, tidak pernah massal).
  final int maxEvictPerPass;

  final int maxTrackedEntries;

  final Map<String, _ValueStat> _stats = {};

  /// Satu set entri yang di-surface ke prompt pada turn berjalan.
  Set<String> beginTurn() => <String>{};

  /// Rekam dampak satu turn: entri [surfaced] di-surface dan turn berakhir
  /// [success]. Deterministik; id kosong diabaikan.
  void feedback({
    required Set<String> surfaced,
    required bool success,
  }) {
    for (final id in surfaced) {
      if (id.isEmpty) continue;
      final stat = _stats.putIfAbsent(id, _ValueStat.new);
      stat.surfacedTurns += 1;
      if (success) {
        stat.successTurns += 1;
      } else {
        stat.failTurns += 1;
      }
    }
    _prune();
  }

  /// Usefulness entri 0..1 dengan shrinkage Laplace (succ+1)/(n+2) —
  /// entri tanpa sampel dinilai netral 0.5 (tidak pernah jadi kandidat).
  double usefulness(String id) {
    final stat = _stats[id];
    if (stat == null || stat.surfacedTurns == 0) return 0.5;
    return (stat.successTurns + 1) / (stat.surfacedTurns + 2);
  }

  bool hasEnoughSamples(String id) =>
      (_stats[id]?.surfacedTurns ?? 0) >= minSamples;

  /// Pass eviksi atas [memory]. Entri krusial (importance >= 0.8 atau tag
  /// `crucial`) yang terbukti rendah nilainya diganti pointer ringkas;
  /// sisanya dihapus. Deterministik; kandidat diurutkan usefulness naik.
  ValueDensityReport evictPass(
    LayeredMemory memory, {
    DateTime? now,
  }) {
    final at = (now ?? DateTime.now()).toUtc();
    final candidates = <(double, String, MemoryEntry)>[];
    for (final entry in memory.all) {
      if (!hasEnoughSamples(entry.id)) continue;
      candidates.add((usefulness(entry.id), entry.id, entry));
    }
    candidates.sort((a, b) {
      final byScore = a.$1.compareTo(b.$1);
      if (byScore != 0) return byScore;
      return a.$2.compareTo(b.$2);
    });
    var evicted = 0;
    var pointers = 0;
    for (final (score, _, entry) in candidates) {
      if (evicted + pointers >= maxEvictPerPass) break;
      if (score >= floor) break;
      final crucial = entry.importance >= 0.8 ||
          entry.tags.contains('crucial');
      if (crucial) {
        final pointer = MemoryEntry(
          id: '${entry.id}:vd_pointer',
          layer: entry.layer,
          text: '[POINTER] entri ${entry.id} dihapus value-density '
              '(usefulness terbukti rendah); teks semula tersimpan di '
              'riwayat/arsip bila dibutuhkan.',
          importance: 0.3,
          createdAt: at,
          tags: ['value_density_pointer'],
          ownerKey: entry.ownerKey,
          sourceSession: entry.sourceSession,
        );
        memory.add(
          pointer.layer,
          pointer.text,
          importance: pointer.importance,
          tags: pointer.tags,
          ownerKey: pointer.ownerKey,
          sourceSession: pointer.sourceSession,
          id: pointer.id,
          now: at,
        );
        memory.remove(entry.id);
        pointers += 1;
      } else {
        memory.remove(entry.id);
        evicted += 1;
      }
      _stats.remove(entry.id);
    }
    return ValueDensityReport(evicted: evicted, pointers: pointers);
  }

  void _prune() {
    while (_stats.length > maxTrackedEntries) {
      _stats.remove(_stats.keys.first);
    }
  }
}
