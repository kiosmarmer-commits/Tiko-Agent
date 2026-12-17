import 'dart:ffi';
import 'dart:io';

import 'package:sqlite3/open.dart';

bool _loaderConfigured = false;

/// Konfigurasi loader native SQLite sekali per proses.
///
/// Debian/Ubuntu runtime-only memasang `libsqlite3.so.0` tanpa symlink dev
/// `libsqlite3.so`, sehingga loader default `package:sqlite3` gagal padahal
/// library ada dan memory diam-diam jatuh ke JSON fallback. Kedua nama dicoba
/// (paritas dengan loader SQLCipher di simpul_core).
void ensureSqliteLoader() {
  if (_loaderConfigured) return;
  open.overrideFor(OperatingSystem.linux, _loadLinux);
  _loaderConfigured = true;
}

DynamicLibrary _loadLinux() {
  final envPath = Platform.environment['TIKO_SQLITE_PATH'];
  final candidates = [
    if (envPath != null && envPath.isNotEmpty) envPath,
    'libsqlite3.so',
    'libsqlite3.so.0',
  ];
  Object? lastError;
  for (final candidate in candidates) {
    try {
      return DynamicLibrary.open(candidate);
    } catch (e) {
      lastError = e;
    }
  }
  throw StateError('tidak ada libsqlite3: $lastError');
}
