/// Fase 52 — S4 retry ganti kelas strategi (docs/33 §4): saat [LoopDetector]
/// mendeteksi loop, jangan langsung berhenti — beri model kesempatan
/// terbatas untuk mendeklarasikan **axis perubahan** (tool berbeda,
/// dekomposisi berbeda, level abstraksi berbeda, atau eskalasi user).
///
/// Kontrak deterministik:
/// - Retry dengan signature tool+args yang sama seperti loop yang terdeteksi
///   DITOLAK sebelum eksekusi (fail-closed) — pengetukan berulang berubah
///   menjadi eksplorasi bertanda.
/// - Satu signature hanya pernah diberi satu kesempatan ganti-axis; loop
///   berikutnya dengan signature sama langsung mengakhiri turn (perilaku
///   lama `loop_detected` sebagai fallback terakhir).
/// - Jumlah kesempatan di-clamp 1..3; 0 = fitur off.
library;

import 'models.dart';

class StrategyRetryController {
  /// [attempts] di-clamp fail-open 0..[maxAttempts] (pola clamp fase 50):
  /// nilai aneh dari config tidak pernah melempar, hanya dibatasi.
  StrategyRetryController({int attempts = 1})
      : maxChangeAttempts = attempts.clamp(0, maxAttempts);

  /// Cap keras kesempatan ganti-axis per turn.
  static const int maxAttempts = 3;

  final int maxChangeAttempts;

  int _used = 0;
  int _rejectedRepeats = 0;
  final Set<String> _demandedSignatures = <String>{};
  String? _requiredChangeSignature;

  int get used => _used;
  String? get requiredChangeSignature => _requiredChangeSignature;

  /// Jumlah retry signature-identik yang sudah ditolak setelah tuntutan
  /// ganti-axis. Model yang mengulang lagi setelah 1 penolakan dianggap
  /// gagal berubah → turn diakhiri deterministik (fallback lama).

  /// True bila loop ber-signature [signature] masih boleh diberi satu
  /// reprompt ganti-axis (belum pernah untuk signature ini dan kuota
  /// belum habis).
  bool shouldOfferChange(String signature) {
    if (maxChangeAttempts <= 0) return false;
    if (_used >= maxChangeAttempts) return false;
    return !_demandedSignatures.contains(signature);
  }

  /// Tandai kebutuhan ganti-axis untuk [signature]; mengembalikan pesan
  /// system deterministik yang wajib di-inject ke context.
  String demandChange(String signature) {
    // Penolakan identik dihitung per signature yang sedang diwajibkan
    // berubah, bukan lintas beberapa loop berbeda dalam satu turn.
    if (_requiredChangeSignature != signature) {
      _rejectedRepeats = 0;
    }
    _demandedSignatures.add(signature);
    _used += 1;
    _requiredChangeSignature = signature;
    return nudgeMessage;
  }

  /// Pesan penolakan deterministik bila [call] mengulang signature yang
  /// sedang diwajibkan berubah; null bila boleh dieksekusi.
  String? rejectionFor(ToolCall call) {
    final required = _requiredChangeSignature;
    if (required == null) return null;
    return callSignature(call) == required
        ? 'Ditolak deterministik: tool+args sama dengan loop yang baru '
            'terdeteksi. Wajib ganti axis perubahan terlebih dahulu — '
            'pilih tool berbeda, dekomposisi berbeda, level abstraksi '
            'berbeda, atau eskalasi ke user.'
        : null;
  }

  /// Catat satu penolakan retry-identik; true bila model sudah melewati
  /// toleransi (≥2 penolakan untuk tuntutan yang sama) dan turn wajib
  /// diakhiri dengan `loop_detected`.
  bool registerRejectedRepeat() {
    _rejectedRepeats += 1;
    return _rejectedRepeats >= 2;
  }

  /// Reset state antar-turn: kuota ganti-axis kembali penuh dan tidak ada
  /// signature yang ditolak.
  void reset() {
    _used = 0;
    _rejectedRepeats = 0;
    _demandedSignatures.clear();
    _requiredChangeSignature = null;
  }

  /// Signature loop yang sama dengan [LoopDetector]: `name:argsHash`.
  static String callSignature(ToolCall call) =>
      '${call.name}:${call.argsHash}';

  /// Instruksi ganti-axis (deterministik, bahasa Indonesia).
  static const String nudgeMessage =
      '[RETRY STRATEGI] Loop terdeteksi (tool+args sama berulang). Sebelum '
      'melanjutkan, WAJIB deklarasikan satu axis perubahan secara eksplisit: '
      '(1) tool berbeda, (2) dekomposisi tugas berbeda, (3) level abstraksi '
      'berbeda, atau (4) eskalasi ke user. Memanggil ulang tool+args yang '
      'sama akan ditolak deterministik.';
}
