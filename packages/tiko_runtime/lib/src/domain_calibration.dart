/// Fase 53 — S10 kalibrasi ketidakpastian per-domain (docs/33 §5):
/// confidence per langkah dibandingkan realita (tool error / sukses) → peta
/// kalibrasi per tool/domain; domain buruk → verifikasi wajib; domain
/// andal → otonom. Kebijakan approval mengikuti rekam jejak terukur,
/// bukan hanya config statis.
///
/// Deterministik (tanpa LLM): keandalan dihitung dengan shrinkage Laplace
/// terhadap hasil observasi tool (sumber yang sama dengan self-model S3).
/// Saat ini masih advisory-telemetry + blok prompt; keterikatan gate
/// approval nyata menyusul setelah data cukup — dicatat jujur di docs/33.
library;

class DomainCalibrationReport {
  const DomainCalibrationReport({required this.entries});

  /// Entri [domain, keandalan, attempts] untuk domain bermasalah saja.
  final List<Map<String, dynamic>> entries;

  Map<String, dynamic> toJson() => {'domains': entries};
}

class DomainCalibration {
  DomainCalibration({
    this.minSamples = 5,
    this.unreliableBelow = 0.5,
    this.maxTrackedDomains = 128,
  });

  /// Observasi minimum sebelum domain dinilai.
  final int minSamples;

  /// Domain dengan keandalan di bawah ini = perlu verifikasi wajib.
  final double unreliableBelow;

  final int maxTrackedDomains;

  final Map<String, List<bool>> _outcomes = {};

  void observe(String tool, bool isError) {
    if (tool.trim().isEmpty) return;
    final list = _outcomes.putIfAbsent(tool, () => <bool>[]);
    list.add(!isError);
    while (list.length > 64) {
      list.removeAt(0);
    }
    while (_outcomes.length > maxTrackedDomains) {
      _outcomes.remove(_outcomes.keys.first);
    }
  }

  /// Keandalan domain 0..1 dengan shrinkage Laplace; tanpa sampel = 0.5
  /// (netral, tidak pernah memicu kebijakan).
  double reliability(String tool) {
    final list = _outcomes[tool];
    if (list == null || list.isEmpty) return 0.5;
    final successes = list.where((s) => s).length;
    return (successes + 1) / (list.length + 2);
  }

  bool hasEnoughSamples(String tool) =>
      (_outcomes[tool]?.length ?? 0) >= minSamples;

  /// Domain buruk → verifikasi wajib sebelum klaim dipercaya.
  bool requiresVerification(String tool) =>
      hasEnoughSamples(tool) && reliability(tool) < unreliableBelow;

  /// Blok prompt advisory untuk domain bermasalah; null bila tidak ada.
  String? advisoryBlock() {
    final bad = <String>[];
    for (final tool in _outcomes.keys.toList()..sort()) {
      if (requiresVerification(tool)) {
        bad.add(tool);
      }
    }
    if (bad.isEmpty) return null;
    final lines = <String>[];
    for (final tool in bad) {
      final list = _outcomes[tool]!;
      final failures = list.where((s) => !s).length;
      final rel = reliability(tool).toStringAsFixed(2);
      lines.add('- $tool: keandalan $rel ($failures/${list.length} gagal) '
          '— WAJIB verifikasi hasil (test/cek ulang) sebelum dijadikan '
          'dasar klaim.');
    }
    return '[KALIBRASI DOMAIN — rekam jejak terukur]\n'
        '${lines.join('\n')}';
  }

  /// Laporan domain bermasalah (untuk event/telemetry).
  DomainCalibrationReport report() {
    final entries = <Map<String, dynamic>>[];
    for (final tool in _outcomes.keys.toList()..sort()) {
      if (requiresVerification(tool)) {
        entries.add({
          'domain': tool,
          'reliability': reliability(tool),
          'attempts': _outcomes[tool]!.length,
        });
      }
    }
    return DomainCalibrationReport(entries: entries);
  }
}
