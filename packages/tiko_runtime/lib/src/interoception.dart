/// Fase 51 — S1 interoception (docs/33 §3): satu baris status jujur tentang
/// kondisi agent disuntik ke system prompt tiap turn.
///
/// Motivasi: model dalam loop tool-call tidak "merasa" sisa budgetnya —
/// iterasi berhenti mendadak saat cap tercapai, tanpa kesempatan
/// menyesuaikan rencana. Baris interoception memberi sinyal itu: iterasi
/// maks per turn, kredit harian terpakai/sisa, dan kegagalan tool
/// berurutan.
///
/// Konvensi repo:
/// - Deterministik, tanpa LLM, tanpa jaringan; default ON karena murah
///   (satu baris) dan dapat dimatikan via `agent.interoception: false`.
/// - Never-raises: formatter mengembalikan string kosong bila data tidak
///   tersedia, bukan melempar.
/// - Teks bebas-konten: hanya statistik turn, tidak pernah memuat isi
///   pesan/tool.
library;

/// Pelacak kegagalan tool berurutan per sesi (fase 51 — S1 interoception).
///
/// State in-memory ringan; reset ke 0 setiap kali ada tool call sukses
/// untuk sesi terkait. Map literal (insertion-ordered) supaya cap jumlah
/// sesi terlacak berperilaku FIFO deterministik. Never-raises.
class ConsecutiveToolFailures {
  final Map<String, int> _counts = <String, int>{};

  static const int maxTrackedSessions = 256;

  /// Catat hasil satu tool call untuk [sessionId].
  void observe(String sessionId, bool isError) {
    if (sessionId.isEmpty) return;
    final current = _counts[sessionId] ?? 0;
    _counts[sessionId] = isError ? current + 1 : 0;
    while (_counts.length > maxTrackedSessions) {
      _counts.remove(_counts.keys.first);
    }
  }

  /// Jumlah kegagalan berurutan terakhir untuk [sessionId] (0 bila nihil).
  int forSession(String sessionId) => _counts[sessionId] ?? 0;
}

/// Susun satu baris interoception untuk system prompt turn ini.
///
/// [maxIterations] ≤ 0 → komponen iterasi dilewati. [remainingUsd] null →
/// tanpa limit harian. [consecutiveFailures] 0 → dilewati. String kosong
/// bila tidak ada komponen yang layak tampil (pemanggil melewatkan
/// penyuntikan bila kosong).
String formatInteroceptionLine({
  required int maxIterations,
  required double spentUsd,
  double? remainingUsd,
  required int consecutiveFailures,
}) {
  final parts = <String>[];
  if (maxIterations > 0) {
    parts.add('iterasi maks turn ini: $maxIterations');
  }
  if (remainingUsd != null) {
    parts.add('kredit hari ini: \$${spentUsd.toStringAsFixed(2)} '
        'dari \$${(spentUsd + remainingUsd).toStringAsFixed(2)} '
        '(sisa \$${remainingUsd.toStringAsFixed(2)})');
  } else if (spentUsd > 0) {
    parts.add('kredit terpakai hari ini: \$${spentUsd.toStringAsFixed(2)} '
        '(tanpa limit)');
  }
  if (consecutiveFailures > 0) {
    parts.add('kegagalan tool berurutan: $consecutiveFailures — '
        'jangan ulangi pendekatan yang sama');
  }
  if (parts.isEmpty) return '';
  return '[STATUS AGENT] ${parts.join('; ')}. '
      'Sesuaikan rencana bila mendekati batas.';
}
