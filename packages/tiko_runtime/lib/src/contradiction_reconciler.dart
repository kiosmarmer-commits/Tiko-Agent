/// Fase 53 — S9 rekonsiliasi kontradiksi (docs/33 §5): deteksi konflik
/// antar fakta aktif (similarity tinggi tapi isi berbeda — marker negasi
/// atau angka berbeda), lalu paksa resolusi deterministik memakai
/// [ProvenanceTrust.resolveConflict] (S5): provenance lebih tinggi menang;
/// seri → terbaru menang. Pihak kalah ditandai `pending` (perlu
/// verifikasi), tidak pernah dihapus — riwayat tetap utuh.
///
/// Deterministik tanpa LLM; scan O(n²) di-cap; never-raises.
library;

import 'package:agent_core/agent_core.dart';

class ContradictionReport {
  ContradictionReport({
    this.scanned = 0,
    this.conflicts = 0,
    this.flagged = 0,
  });

  int scanned = 0;
  int conflicts = 0;

  /// Fakta pihak kalah yang ditandai `pending` (perlu verifikasi).
  int flagged = 0;

  Map<String, dynamic> toJson() => {
        'scanned': scanned,
        'conflicts': conflicts,
        'flagged': flagged,
      };
}

class ContradictionReconciler {
  const ContradictionReconciler({
    this.maxScan = 500,
    this.similarityThreshold = 0.5,
  });

  /// Cap pasangan yang discan per pass (anti-O(n²) pada store besar).
  final int maxScan;

  /// Kemiripan token minimum agar dua fakta dianggap bicara hal yang sama.
  final double similarityThreshold;

  /// Deteksi + resolusi konflik atas daftar fakta aktif. Mengembalikan
  /// daftar fakta pihak kalah yang wajib ditandai `pending` oleh pemanggil
  /// (reconciler murni — tanpa efek samping store).
  ContradictionReport reconcile(
    List<Fact> facts,
    void Function(Fact loser, Fact winner) onFlag,
  ) {
    final report = ContradictionReport();
    final active = facts
        .where((f) => f.state == 'active' && f.text.trim().isNotEmpty)
        .take(maxScan)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    report.scanned = active.length;
    final flaggedIds = <String>{};
    for (var i = 0; i < active.length; i++) {
      for (var j = i + 1; j < active.length; j++) {
        final a = active[i];
        final b = active[j];
        if (_sameOwner(a, b) && _conflicts(a, b)) {
          report.conflicts += 1;
          final resolution = ProvenanceTrust.resolveConflict(a, b);
          if (flaggedIds.add(resolution.loser.id)) {
            report.flagged += 1;
            onFlag(resolution.loser, resolution.winner);
          }
        }
      }
    }
    return report;
  }

  bool _sameOwner(Fact a, Fact b) => a.ownerKey == b.ownerKey;

  /// Konflik = topik sama (token overlap tinggi) TAPI isi berbeda:
  /// ada marker negasi asimetris, atau angka dalam teks berbeda.
  bool _conflicts(Fact a, Fact b) {
    final tokensA = _tokens(a.text);
    final tokensB = _tokens(b.text);
    if (tokensA.isEmpty || tokensB.isEmpty) return false;
    final union = tokensA.union(tokensB).length;
    final overlap = tokensA.intersection(tokensB).length / union;
    if (overlap < similarityThreshold) return false;
    if (a.text.trim() == b.text.trim()) return false;
    final negA = _hasNegation(a.text);
    final negB = _hasNegation(b.text);
    if (negA != negB) return true;
    final numsA = _numbers(a.text);
    final numsB = _numbers(b.text);
    if (numsA.isNotEmpty && numsB.isNotEmpty && !_setEquals(numsA, numsB)) {
      return true;
    }
    return false;
  }

  static bool _hasNegation(String text) {
    final t = ' ${text.toLowerCase()} ';
    return t.contains(' tidak ') ||
        t.contains(' bukan ') ||
        t.contains('never ') ||
        t.contains(' not ');
  }

  static Set<String> _numbers(String text) =>
      RegExp(r'\d+').allMatches(text).map((m) => m.group(0)!).toSet();

  static bool _setEquals(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  static Set<String> _tokens(String text) => text
      .toLowerCase()
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((t) => t.length >= 3)
      .toSet();
}
