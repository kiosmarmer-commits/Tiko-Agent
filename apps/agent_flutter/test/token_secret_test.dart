import 'dart:io';

import 'package:agent_flutter/daemon/token_secret.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempHome;

  setUp(() {
    tempHome = Directory.systemTemp.createTempSync('tiko-token-secret-test-');
  });

  tearDown(() {
    tempHome.deleteSync(recursive: true);
  });

  group('M4 (docs/30): persistensi token opt-in (SecretStore)', () {
    test('roundtrip simpan-baca dengan passphrase', () async {
      final ok = await saveTokenSecret(
        home: tempHome.path,
        token: 'tok-1234567890abcdef1234567890abcdef',
        passphrase: 'passphrase-test',
      );
      expect(ok, isTrue);

      final saved = File(
        p.join(tempHome.path, 'data', 'api.secrets'),
      );
      expect(saved.existsSync(), isTrue);

      final read = await readSavedToken(
        home: tempHome.path,
        passphrase: 'passphrase-test',
      );
      expect(read, 'tok-1234567890abcdef1234567890abcdef');
    });

    test('tanpa passphrase → gagal simpan dan baca (fail-closed)', () async {
      expect(
        await saveTokenSecret(
          home: tempHome.path,
          token: 'tok',
          passphrase: null,
        ),
        isFalse,
      );
      expect(
        await saveTokenSecret(
          home: tempHome.path,
          token: 'tok',
          passphrase: '',
        ),
        isFalse,
      );
      expect(
        await readSavedToken(home: tempHome.path, passphrase: null),
        isNull,
      );
      expect(
        File(p.join(tempHome.path, 'data', 'api.secrets')).existsSync(),
        isFalse,
      );
    });

    test('passphrase salah → null (tidak crash)', () async {
      await saveTokenSecret(
        home: tempHome.path,
        token: 'tok-1234567890abcdef1234567890abcdef',
        passphrase: 'benar',
      );
      expect(
        await readSavedToken(home: tempHome.path, passphrase: 'salah'),
        isNull,
      );
    });

    test('file korup → null (fail-closed, minta input ulang)', () async {
      Directory(p.join(tempHome.path, 'data')).createSync(recursive: true);
      File(p.join(tempHome.path, 'data', 'api.secrets'))
          .writeAsStringSync('bukan-format-dikenal');
      expect(
        await readSavedToken(
          home: tempHome.path,
          passphrase: 'passphrase-test',
        ),
        isNull,
      );
    });

    test('delete menghapus file secret (best-effort)', () async {
      await saveTokenSecret(
        home: tempHome.path,
        token: 'tok-1234567890abcdef1234567890abcdef',
        passphrase: 'passphrase-test',
      );
      final f = File(p.join(tempHome.path, 'data', 'api.secrets'));
      expect(f.existsSync(), isTrue);

      await deleteSavedToken(home: tempHome.path);
      expect(f.existsSync(), isFalse);
      // Delete idempotent — tanpa file tetap sukses tanpa throw.
      await deleteSavedToken(home: tempHome.path);
    });
  });
}
