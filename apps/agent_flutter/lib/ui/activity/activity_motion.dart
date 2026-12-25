/// Token gerak untuk animasi aktivitas chat (AV, tabel T-1 spesifikasi v1.1).
///
/// Sengaja berada di berkas sendiri agar `lib/ui/theme.dart` (TikoMotion) tidak
/// perlu diubah pada kandidat ini. Bila disetujui, nilai ini dapat dipindah ke
/// `TikoMotion` tanpa mengubah angkanya.
abstract final class ActivityMotion {
  /// Sapuan shimmer pada teks label.
  static const Duration shimmer = Duration(milliseconds: 1600);

  /// Siklus aktivitas standar (file, mcp, memory, generic).
  static const Duration activity = Duration(milliseconds: 1200);

  /// Siklus aktivitas lambat (web, approval).
  static const Duration activitySlow = Duration(milliseconds: 1800);

  /// Periode kursor berkedip (tampak 530 ms, hilang 530 ms).
  static const Duration caret = Duration(milliseconds: 1060);

  /// Masuknya baris timeline baru.
  static const Duration stepEnter = Duration(milliseconds: 160);

  /// Gambar centang langkah selesai.
  static const Duration check = Duration(milliseconds: 240);
}
