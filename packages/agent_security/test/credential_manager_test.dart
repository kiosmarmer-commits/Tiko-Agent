import 'dart:convert';
import 'dart:io';

import 'package:agent_security/agent_security.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late String storagePath;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cred_mgr_test');
    storagePath =
        '${dir.path}${Platform.pathSeparator}credentials.json';
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('addCredential tersimpan dan bisa dibaca ulang', () async {
    final mgr = CredentialManager(storagePath: storagePath);
    await mgr.initialize();
    await mgr.addCredential(provider: 'openai', key: 'sk-abc');
    final fresh = CredentialManager(storagePath: storagePath);
    await fresh.initialize();
    final entry = await fresh.getCredential(provider: 'openai');
    expect(entry, isNotNull);
    expect(entry!.key, 'sk-abc');
  });

  test('file kredensial 600 di POSIX', () async {
    final mgr = CredentialManager(storagePath: storagePath);
    await mgr.initialize();
    await mgr.addCredential(provider: 'openai', key: 'sk-abc');
    if (!Platform.isWindows) {
      final stat = await File(storagePath).stat();
      expect(stat.mode & 511, 384); // 0600
    }
  });

  test('permission longgar diperketat saat initialize', () async {
    await File(storagePath).writeAsString('{"openai":[]}');
    if (!Platform.isWindows) {
      await Process.run('chmod', ['644', storagePath]);
      final mgr = CredentialManager(storagePath: storagePath);
      await mgr.initialize();
      final stat = await File(storagePath).stat();
      expect(stat.mode & 511, 384); // 0600
    }
  });

  test('kegagalan simpan tidak ditelan', () async {
    final mgr = CredentialManager(
      storagePath: '${dir.path}/tidak_ada/secrets/credentials.json',
    );
    await mgr.initialize();
    await expectLater(
      mgr.addCredential(provider: 'openai', key: 'sk-abc'),
      completes,
    );
    final broken = CredentialManager(storagePath: '/proc/forbidden/cred.json');
    await broken.initialize();
    await expectLater(
      broken.addCredential(provider: 'openai', key: 'sk-abc'),
      throwsA(anything),
    );
  });

  test('ID kredensial CSPRNG: unik dan hex 32 char', () async {
    final mgr = CredentialManager(storagePath: storagePath);
    await mgr.initialize();
    await mgr.addCredential(provider: 'openai', key: 'sk-1');
    await mgr.addCredential(provider: 'openai', key: 'sk-2');
    final a = await mgr.getCredential(provider: 'openai');
    final b = await mgr.getCredential(provider: 'openai');
    expect(a!.id, isNot(equals(b!.id)));
    expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(a.id), isTrue);
  });
  // R2 (docs/31): TTL + rotasi terjadwal — enforceRotation me-revoke
  // kredensial kadaluarsa, idempoten, dan stats() tanpa nilai key.

  test('R2: enforceRotation me-revoke entri kadaluarsa dan menyisakan segar', () async {
    final mgr = CredentialManager(storagePath: storagePath);
    await mgr.initialize();
    await mgr.addCredential(provider: 'openai', key: 'sk-old');
    await mgr.addCredential(provider: 'openai', key: 'sk-new');
    final before = mgr.entriesForProvider('openai');
    expect(before.length, 2);
    // Tandai entri pertama berusia 200 hari.
    final raw = await File(storagePath).readAsString();
    final data = (jsonDecode(raw) as Map<String, dynamic>).cast<String, dynamic>();
    final list = (data['openai'] as List).cast<Map<String, dynamic>>();
    final oldAt = DateTime.now().toUtc().subtract(const Duration(days: 200));
    list[0]['createdAt'] = oldAt.toIso8601String();
    await File(storagePath).writeAsString(jsonEncode(data));
    final fresh = CredentialManager(storagePath: storagePath);
    await fresh.initialize();
    final removed = await fresh.enforceRotation(maxAge: const Duration(days: 90));
    expect(removed.length, 1);
    final after = fresh.entriesForProvider('openai');
    expect(after.length, 1);
    expect(after.first.maskedKey, 'sk****ew');
  });

  test('R2: enforceRotation idempoten tanpa entri kadaluarsa', () async {
    final mgr = CredentialManager(storagePath: storagePath);
    await mgr.initialize();
    await mgr.addCredential(provider: 'openai', key: 'sk-1');
    final first = await mgr.enforceRotation(maxAge: const Duration(days: 90));
    final mtime1 = File(storagePath).lastModifiedSync();
    final second = await mgr.enforceRotation(maxAge: const Duration(days: 90));
    expect(first, isEmpty);
    expect(second, isEmpty);
    expect(File(storagePath).lastModifiedSync(), mtime1);
  });

  test('R2: markRotated menyetel ulang usia TTL dan counter', () async {
    final mgr = CredentialManager(storagePath: storagePath);
    await mgr.initialize();
    await mgr.addCredential(provider: 'openai', key: 'sk-1');
    final entry = await mgr.getCredential(provider: 'openai');
    await mgr.reportFailure(entry!.id);
    await mgr.markRotated(entry.id);
    final view = mgr.findCredential(entry.id);
    expect(view, isNotNull);
    final age = DateTime.now().toUtc().difference(view!.createdAt!);
    expect(age.inMinutes, lessThan(5));
    expect(view.usageCount, 0);
    expect(view.failures, 0);
    await expectLater(mgr.markRotated('tidak-ada'), throwsA(anything));
  });

  test('R2: stats() merangkum per provider tanpa nilai key', () async {
    final mgr = CredentialManager(storagePath: storagePath);
    await mgr.initialize();
    await mgr.addCredential(provider: 'openai', key: 'sk-secret-value');
    await mgr.addCredential(provider: 'anthropic', key: 'ak-1');
    final stats = mgr.stats();
    expect(stats.length, 2);
    expect(stats.first.provider, 'anthropic');
    final openai = stats.firstWhere((s) => s.provider == 'openai');
    expect(openai.count, 1);
    final encoded = jsonEncode([for (final s in stats) s.toJson()]);
    expect(encoded.contains('sk-secret-value'), isFalse);
  });
}
