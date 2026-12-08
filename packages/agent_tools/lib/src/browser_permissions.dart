/// Preset izin browser (paritas Antigravity `read_url` / `execute_url` /
/// `download_url`, docs/36 §browser): kontrol granular apa yang boleh
/// dilakukan agent pada browser tanpa konfirmasi.
///
/// - `read_url` — navigasi, baca konten, screenshot, PDF, dan observasi
///   (termasuk recording screencast).
/// - `execute_url` — aksi yang mengubah halaman: klik, ketik, isi form,
///   submit, evaluasi JS, kelola cookie.
/// - `download_url` — menulis file ke disk (screenshot/PDF ke path,
///   rekaman frame). Tanpa ini, screenshot tetap bisa dikembalikan inline
///   (base64) namun tidak pernah menyentuh filesystem.
///
/// Semua default `true` (kompatibel dengan konfigurasi lama); mematikan
/// bersifat fail-closed — aksi yang butuh kapabilitas nonaktif ditolak
/// dengan pesan eksplisit, bukan diam-diam dilewati.
class BrowserPermissions {
  const BrowserPermissions({
    this.readUrl = true,
    this.executeUrl = true,
    this.downloadUrl = true,
  });

  final bool readUrl;
  final bool executeUrl;
  final bool downloadUrl;

  static const allowAll = BrowserPermissions();

  /// Parse dari config `browser.permissions.{read_url,execute_url,download_url}`.
  /// Nilai non-bool atau absent → default `true` (kompatibel, bukan fail-closed
  /// terhadap config lama yang tidak punya section ini).
  static BrowserPermissions parseConfig(Map<String, dynamic>? raw) {
    if (raw == null) return allowAll;
    bool flag(String key) => raw[key] is bool ? raw[key] as bool : true;
    return BrowserPermissions(
      readUrl: flag('read_url'),
      executeUrl: flag('execute_url'),
      downloadUrl: flag('download_url'),
    );
  }

  /// Kapabilitas yang dibutuhkan aksi tool browser.
  /// `read` = observasi; `execute` = mengubah halaman.
  static String capabilityForAction(String action) {
    const executeActions = {
      'evaluate',
      'click',
      'type',
      'fill_form',
      'submit_form',
      'set_cookie',
      'delete_cookie',
    };
    return executeActions.contains(action) ? 'execute' : 'read';
  }

  /// null = diizinkan; string = pesan penolakan fail-closed.
  /// [writesFile] true bila aksi akan menulis file ke disk.
  String? denialFor(String action, {bool writesFile = false}) {
    final capability = capabilityForAction(action);
    if (capability == 'execute' && !executeUrl) {
      return 'browser: aksi "$action" butuh izin execute_url yang dinonaktifkan';
    }
    if (capability == 'read' && !readUrl) {
      return 'browser: aksi "$action" butuh izin read_url yang dinonaktifkan';
    }
    if (writesFile && !downloadUrl) {
      return 'browser: aksi "$action" menulis file ke disk '
          'butuh izin download_url yang dinonaktifkan';
    }
    return null;
  }
}
