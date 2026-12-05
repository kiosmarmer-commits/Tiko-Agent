/// Fase 53 — S11 value-of-information gating (docs/33 §5): langkah
/// eksplorasi (read/search/list) wajib menyatakan keputusan yang akan
/// berubah. Gelombang awal = advisory-telemetry (pola `task_classifier`):
/// panggilan eksplorasi tanpa deklarasi VOI dihitung dan dilaporkan —
/// belum menjadi gate yang menolak eksekusi.
///
/// Deklarasi VOI dideteksi deterministik dari argumen tool: argumen
/// `voi` / `alasan_keputusan` / `reason` (string non-kosong) dianggap
/// deklarasi. Deterministik, never-raises.
library;

class VoiStats {
  int exploratoryCalls = 0;
  int declaredCalls = 0;

  double get declaredRatio =>
      exploratoryCalls == 0 ? 1.0 : declaredCalls / exploratoryCalls;

  Map<String, dynamic> toJson() => {
        'exploratory_calls': exploratoryCalls,
        'declared_calls': declaredCalls,
        'declared_ratio': declaredRatio,
      };
}

class VoiGate {
  VoiGate({this.advisoryEveryCalls = 25, this.maxTrackedTools = 64});

  final int advisoryEveryCalls;
  final int maxTrackedTools;

  final VoiStats total = VoiStats();
  final Map<String, VoiStats> _perTool = {};

  /// Nama tool dianggap eksplorasi bila mengandung salah satu marker ini.
  static const List<String> _markers = [
    'read',
    'search',
    'list',
    'find',
    'grep',
    'cat',
    'ls',
    'lookup',
    'show',
    'fetch',
    'view',
    'check',
    'inspect',
    'peek',
  ];

  static const List<String> _declarationKeys = [
    'voi',
    'alasan_keputusan',
    'reason',
  ];

  bool isExploratory(String tool) {
    final t = tool.toLowerCase();
    return _markers.any(t.contains);
  }

  /// True bila [args] membawa deklarasi VOI yang layak.
  bool declaresVoi(Map<String, dynamic> args) {
    for (final key in _declarationKeys) {
      final v = args[key];
      if (v is String && v.trim().length >= 8) return true;
    }
    return false;
  }

  /// Observasi satu tool call eksplorasi; kembalikan true bila pass ini
  /// adalah momen advisory (untuk emit event oleh pemanggil).
  bool observe(String tool, Map<String, dynamic> args) {
    if (!isExploratory(tool)) return false;
    final declared = declaresVoi(args);
    total
      ..exploratoryCalls += 1
      ..declaredCalls += declared ? 1 : 0;
    if (_perTool.length < maxTrackedTools || _perTool.containsKey(tool)) {
      final s = _perTool.putIfAbsent(tool, VoiStats.new);
      s
        ..exploratoryCalls += 1
        ..declaredCalls += declared ? 1 : 0;
    }
    return total.exploratoryCalls % advisoryEveryCalls == 0;
  }

  /// Blok advisory prompt bila rasio deklarasi rendah; null bila cukup.
  String? advisoryBlock({double minRatio = 0.3}) {
    if (total.exploratoryCalls < advisoryEveryCalls) return null;
    if (total.declaredRatio >= minRatio) return null;
    final pct = (total.declaredRatio * 100).toStringAsFixed(0);
    return '[VOI ADVISORY] $pct% langkah eksplorasi menyatakan keputusan '
        'yang akan berubah. Sebelum membaca/mencari lagi, nyatakan dulu: '
        '"keputusan apa yang berubah bila info ini didapat" — mulai dari '
        'sumber yang paling mungkin mengubah keputusan itu.';
  }

  Map<String, dynamic> perToolJson() => {
        for (final e in _perTool.entries) e.key: e.value.toJson(),
      };
}
