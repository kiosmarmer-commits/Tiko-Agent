/// Stub web (dart:io/dart:ffi tidak tersedia): token TIDAK pernah disimpan.
/// Fail-closed total — pengguna tetap memakai input manual per sesi.
Future<bool> saveTokenSecret({
  required String home,
  required String token,
  required String? passphrase,
}) async => false;

Future<String?> readSavedToken({
  required String home,
  required String? passphrase,
}) async => null;

Future<void> deleteSavedToken({required String home}) async {}
