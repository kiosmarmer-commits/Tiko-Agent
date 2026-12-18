import 'dart:io';

import 'package:path/path.dart' as p;

int _tmpSeq = 0;

/// Penyimpanan token OAuth Nous Portal (RFC 8628) hasil `tiko portal login`.
///
/// Mirip [ApiTokenStore]: file disimpan di direktori data runtime, tidak
/// pernah masuk log/config, dan di host POSIX dibatasi permission owner
/// read/write (0600). Runtime membaca token ini hanya bila
/// `nous_portal.enabled: true` dan SecretRef `nous_portal.api_key` kosong.
class PortalTokenStore {
  PortalTokenStore._();

  static String pathFor(String dataDir) => p.join(dataDir, 'portal.token');

  static Future<void> write(String dataDir, String token) async {
    final value = token.trim();
    if (value.isEmpty) {
      throw ArgumentError('token portal tidak boleh kosong.');
    }
    final directory = Directory(dataDir);
    await directory.create(recursive: true);
    final target = File(pathFor(dataDir));
    final temporary = File('${target.path}.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp');
    await temporary.writeAsString('$value\n', flush: true);
    if (!Platform.isWindows) {
      final result = await Process.run('chmod', ['600', temporary.path]);
      if (result.exitCode != 0) {
        try {
          await temporary.delete();
        } catch (_) {
          // best-effort
        }
        throw StateError(
          'Tidak dapat mengamankan permission file token portal: '
          '${result.stderr}',
        );
      }
    }
    try {
      await temporary.rename(target.path);
    } on FileSystemException {
      // Windows tidak selalu mengizinkan rename menimpa file tujuan.
      if (await target.exists()) await target.delete();
      await temporary.rename(target.path);
    }
  }

  static Future<String?> read(String dataDir) async {
    final file = File(pathFor(dataDir));
    if (await FileSystemEntity.type(file.path, followLinks: false) ==
        FileSystemEntityType.link) {
      throw FileSystemException(
        'File token portal tidak boleh berupa symlink',
        file.path,
      );
    }
    if (!await file.exists()) return null;
    if (await file.length() > 4096) {
      throw FileSystemException('File token portal terlalu besar', file.path);
    }
    final token = (await file.readAsString()).trim();
    return token.isEmpty ? null : token;
  }

  static Future<void> delete(String dataDir) async {
    final file = File(pathFor(dataDir));
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // best-effort — logout tidak boleh gagal keras bila file hilang.
    }
  }
}
