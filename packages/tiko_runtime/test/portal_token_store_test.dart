import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// G2 (docs/38) — PortalTokenStore: token OAuth Nous Portal disimpan di
/// dataDir dengan permission 0600 (POSIX), atomic rename, dan delete aman.
void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko-portal-token-');
  });

  tearDown(() async {
    if (await temp.exists()) {
      await temp.delete(recursive: true);
    }
  });

  test('write -> read mengembalikan token yang sama', () async {
    await PortalTokenStore.write(temp.path, ' portal-token-abc ');
    final read = await PortalTokenStore.read(temp.path);
    expect(read, 'portal-token-abc');
  });

  test('file token permission 0600 di POSIX', () async {
    await PortalTokenStore.write(temp.path, 'portal-token-abc');
    if (Platform.isWindows) return;
    final stat = await File(PortalTokenStore.pathFor(temp.path)).stat();
    // Hanya owner read/write (600 desimal = 0600 oktal) — tanpa bit lain
    // (511 = mask 0777 oktal).
    expect(stat.mode & 511, 384);
  });

  test('token kosong ditolak', () async {
    await expectLater(
      PortalTokenStore.write(temp.path, '   '),
      throwsArgumentError,
    );
  });

  test('belum ada token -> read null', () async {
    expect(await PortalTokenStore.read(temp.path), isNull);
  });

  test('delete menghapus token; delete ulang tetap aman', () async {
    await PortalTokenStore.write(temp.path, 'portal-token-abc');
    await PortalTokenStore.delete(temp.path);
    expect(await PortalTokenStore.read(temp.path), isNull);
    await PortalTokenStore.delete(temp.path);
  });
}
