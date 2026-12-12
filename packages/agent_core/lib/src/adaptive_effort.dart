/// GAP-3 (docs/42): thinking budget adaptif per turn.
///
/// [reasoning_effort.dart] Tiko berbasis knob eksplisit (/reasoning, config);
/// riset 2026 (arXiv 2604.05164, 2510.27042, 2608.26442) menunjukkan alokasi
/// effort per tingkat kesulitan turn memangkas token reasoning tanpa
/// menurunkan success rate. Controller ini deterministik dan hemat: level
/// ringan -> low, sedang -> null (unset tetap unset: provider default dan
/// prompt cache tidak tersentuh), berat -> high; streak turn bermasalah
/// (loop / error tool) menaikkan level secara terbatas.
class AdaptiveEffortSignals {
  const AdaptiveEffortSignals({
    this.complexity = 'sedang',
    this.needTools = false,
    this.loopDetectedLastTurn = false,
    this.errorCountLastTurn = 0,
  });

  final String complexity;
  final bool needTools;
  final bool loopDetectedLastTurn;
  final int errorCountLastTurn;
}

class AdaptiveEffortController {
  int _stressStreak = 0;

  /// Jumlah turn bermasalah berturut-turut yang sudah teramati.
  int get stressStreak => _stressStreak;

  /// Catat hasil satu turn; dipanggil host/loop di akhir handle().
  void observeTurn({bool loopDetected = false, int errors = 0}) {
    if (loopDetected || errors > 0) {
      _stressStreak++;
    } else {
      _stressStreak = 0;
    }
  }

  /// Effort canonical untuk turn berjalan, atau null bila wire reasoning
  /// sebaiknya TIDAK dikirim (perilaku lama).
  String? effortForTurn(AdaptiveEffortSignals s) {
    switch (s.complexity) {
      case 'ringan':
        return _stressStreak >= 2 ? 'medium' : 'low';
      case 'berat':
        return 'high';
      default:
        if (s.loopDetectedLastTurn || s.errorCountLastTurn >= 2) {
          return 'high';
        }
        return null;
    }
  }

  void reset() => _stressStreak = 0;
}
