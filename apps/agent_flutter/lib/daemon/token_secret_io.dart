import 'package:agent_security/agent_security.dart';
import 'package:path/path.dart' as p;

/// Implementasi desktop (dart:io) dari [TokenSecretFacade]: token daemon
/// disimpan terenkripsi (XChaCha20-Poly1305, kunci Argon2id) via `SecretStore`
/// di `<home-profil>/data/api.secrets`. Fail-closed: passphrase kosong atau
/// kegagalan baca/tulis tidak pernah crash — cukup null/false.
Future<bool> saveTokenSecret({
  required String home,
  required String token,
  required String? passphrase,
}) async {
  if (passphrase == null || passphrase.isEmpty) return false;
  try {
    final store = SecretStore(
      path: p.join(home, 'data', 'api.secrets'),
      passphrase: passphrase,
    );
    await store.write('api.token', token);
    return true;
  } catch (_) {
    return false;
  }
}

Future<String?> readSavedToken({
  required String home,
  required String? passphrase,
}) async {
  if (passphrase == null || passphrase.isEmpty) return null;
  try {
    final store = SecretStore(
      path: p.join(home, 'data', 'api.secrets'),
      passphrase: passphrase,
    );
    final token = await store.read('api.token');
    return (token != null && token.isNotEmpty) ? token : null;
  } catch (_) {
    return null;
  }
}

Future<void> deleteSavedToken({required String home}) async {
  try {
    final store = SecretStore(
      path: p.join(home, 'data', 'api.secrets'),
      passphrase: 'unused',
    );
    await store.delete();
  } catch (_) {
    // best-effort — file yang tidak bisa dihapus tidak boleh mematikan UI.
  }
}
