/// Fase 52 — S5 provenance-weighted trust (docs/33 §4): fakta memori yang
/// sudah membawa `enum Provenance` kini mendapat bobot trust berjenjang dan
/// kebijakan resolusi konflik deterministik.
///
/// Urutan trust (docs/33 §4 S5): terbukti-eksekusi (bukti `evidence_ledger`)
/// > user > trustedConfig > localFile/web/mcp > memory/agent > unknown.
///
/// Konvensi repo: deterministik (tanpa LLM), tidak mengubah skema DB
/// (kolom `provenance` sudah ada), never-raises pada API modul.
library;

import 'models.dart';

/// Hasil resolusi konflik dua fakta yang saling bertentangan.
class FactConflictResolution {
  const FactConflictResolution({
    required this.winner,
    required this.loser,
    required this.tieBrokenByRecency,
  });

  final Fact winner;
  final Fact loser;

  /// True bila kedua fakta setara provenance dan pemenang ditentukan
  /// waktu (terbaru menang) — konsumen disarankan menandai pihak kalah
  /// sebagai perlu verifikasi.
  final bool tieBrokenByRecency;
}

class ProvenanceTrust {
  const ProvenanceTrust._();

  /// Bobot trust 0..1 sesuai urutan docs/33 §4 S5. [executionProven] true
  /// bila klaim punya bukti eksekusi di `evidence_ledger` — tier tertinggi.
  static double trustScore(Provenance provenance,
      {bool executionProven = false}) {
    if (executionProven) return 1.0;
    return switch (provenance) {
      Provenance.user => 0.9,
      Provenance.trustedConfig => 0.8,
      Provenance.localFile ||
      Provenance.web ||
      Provenance.email ||
      Provenance.mcp =>
        0.6,
      Provenance.memory || Provenance.agent => 0.4,
      Provenance.unknown => 0.2,
    };
  }

  /// Resolusi konflik dua fakta: provenance lebih tinggi menang; bila sama,
  /// terbaru menang (dan hasil ditandai [FactConflictResolution
  /// .tieBrokenByRecency] agar pemanggil bisa menandai pihak kalah).
  /// Deterministik — timestamp null diperlakukan paling lama.
  static FactConflictResolution resolveConflict(Fact a, Fact b) {
    final scoreA = trustScore(a.provenance);
    final scoreB = trustScore(b.provenance);
    if (scoreA != scoreB) {
      return scoreA > scoreB
          ? FactConflictResolution(
              winner: a, loser: b, tieBrokenByRecency: false)
          : FactConflictResolution(
              winner: b, loser: a, tieBrokenByRecency: false);
    }
    final createdA = a.createdAt;
    final createdB = b.createdAt;
    if (createdA == null && createdB == null) {
      return FactConflictResolution(
          winner: a, loser: b, tieBrokenByRecency: true);
    }
    if (createdA == null) {
      return FactConflictResolution(
          winner: b, loser: a, tieBrokenByRecency: true);
    }
    if (createdB == null) {
      return FactConflictResolution(
          winner: a, loser: b, tieBrokenByRecency: true);
    }
    return createdA.isAfter(createdB)
        ? FactConflictResolution(
            winner: a, loser: b, tieBrokenByRecency: true)
        : FactConflictResolution(
            winner: b, loser: a, tieBrokenByRecency: true);
  }

  /// Blok kebijakan sumber untuk langkah berisiko tinggi (S5c): klaim wajib
  /// menyebut derajat sumbernya. Deterministik, statis, tanpa data user.
  static const String policyPromptBlock = '[KEBIJAKAN SUMBER] Untuk langkah '
      'berisiko tinggi (approval/modifikasi permanen), wajib sebut derajat '
      'sumber setiap klaim yang dipakai dasar keputusan, urutan trust: '
      'bukti eksekusi (evidence ledger) > user > config terpercaya > '
      'file/web/mcp > memori/agent > tidak diketahui. Klaim tanpa sumber '
      'diperlakukan paling tidak terpercaya.';
}
