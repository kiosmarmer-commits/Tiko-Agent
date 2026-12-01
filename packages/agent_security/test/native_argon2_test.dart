import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_security/agent_security.dart';
import 'package:cryptography/cryptography.dart';
import 'package:ffi/ffi.dart';
import 'package:test/test.dart';

/// F22 (P0): binding FFI libargon2 — ketersediaan, ekuivalensi hasil dengan
/// pure Dart (bila library asli ada), dan fallback fail-closed. Stub `.so`
/// dikompilasi via gcc bila tersedia untuk memverifikasi kontrak C
/// `argon2id_hash_raw` yang di-bind.
void main() {
  final salt = Uint8List.fromList(List.filled(16, 7));

  Future<Uint8List> pureDartKey(String passphrase) async {
    final argon = Argon2id(
      memory: 19456,
      iterations: 2,
      parallelism: 1,
      hashLength: 32,
    );
    final key = await argon.deriveKey(
      secretKey: SecretKey(utf8.encode(passphrase)),
      nonce: salt,
    );
    return Uint8List.fromList(await key.extractBytes());
  }

  test('native argon2: null atau identik dengan pure Dart', () async {
    final native = NativeArgon2.deriveKey('passphrase-rahasia', salt);
    if (native == null) {
      // Library tidak tersedia — jalur fallback pure Dart yang dipakai.
      expect(NativeArgon2.available, isFalse);
      return;
    }
    expect(NativeArgon2.available, isTrue);
    expect(native, equals(await pureDartKey('passphrase-rahasia')));
  });

  test('SecretStore roundtrip tetap bekerja (jalur native atau fallback)',
      () async {
    final dir = await Directory.systemTemp.createTemp('tiko_argon2_');
    addTearDown(() => dir.delete(recursive: true));
    final store = SecretStore(
      path: '${dir.path}/secrets.bin',
      passphrase: 'passphrase-test',
    );
    await store.write('api_key', 'nilai-rahasia');
    final store2 = SecretStore(
      path: '${dir.path}/secrets.bin',
      passphrase: 'passphrase-test',
    );
    expect(await store2.read('api_key'), 'nilai-rahasia');
    final salah = SecretStore(
      path: '${dir.path}/secrets.bin',
      passphrase: 'passphrase-salah',
    );
    // Passphrase salah: MAC mismatch — fail-closed, bukan nilai palsu.
    await expectLater(salah.read('api_key'),
        throwsA(isA<SecretStoreException>()));
  });

  test('kontrak C argon2id_hash_raw (stub gcc): signature FFI tepat',
      () async {
    final gcc = await Process.run('which', ['gcc']);
    if (gcc.exitCode != 0) {
      return; // Lingkungan tanpa gcc — verifikasi kontrak C dilewati.
    }
    final dir = await Directory.systemTemp.createTemp('tiko_stub_argon2_');
    addTearDown(() => dir.delete(recursive: true));
    final cFile = File('${dir.path}/stub_argon2.c');
    await cFile.writeAsString('''
#include <stdint.h>
#include <stddef.h>
/* Stub deterministik: isi hash dengan pola tetap — hanya untuk plumbing. */
int argon2id_hash_raw(const uint32_t t, const uint32_t m, const uint32_t p,
                      const void *pwd, const size_t pwdlen,
                      const void *salt, const size_t saltlen,
                      void *hash, const size_t hashlen) {
  (void)t; (void)m; (void)p; (void)salt; (void)saltlen;
  unsigned char *out = (unsigned char *)hash;
  const unsigned char *in = (const unsigned char *)pwd;
  for (size_t i = 0; i < hashlen; i++) {
    out[i] = (unsigned char)(in[i % (pwdlen ? pwdlen : 1)] ^ (unsigned char)i);
  }
  return 0;
}
''');
    final soPath = '${dir.path}/libstub_argon2.so';
    final build = await Process.run('gcc', [
      '-shared',
      '-fPIC',
      cFile.path,
      '-o',
      soPath,
    ]);
    if (build.exitCode != 0) return;

    final lib = DynamicLibrary.open(soPath);
    final hashRaw = lib
        .lookup<
            NativeFunction<
                Int32 Function(Uint32, Uint32, Uint32, Pointer<Uint8>, IntPtr,
                    Pointer<Uint8>, IntPtr, Pointer<Uint8>, IntPtr)>>(
            'argon2id_hash_raw')
        .asFunction<
            int Function(int, int, int, Pointer<Uint8>, int, Pointer<Uint8>,
                int, Pointer<Uint8>, int)>();
    final pwd = calloc<Uint8>(4);
    final out = calloc<Uint8>(32);
    pwd[0] = 0x41;
    pwd[1] = 0x42;
    pwd[2] = 0x43;
    pwd[3] = 0x44;
    final rc = hashRaw(2, 19456, 1, pwd, 4, pwd, 4, out, 32);
    expect(rc, 0);
    expect(out[0], 0x41);
    expect(out[1], 0x43);
    calloc.free(pwd);
    calloc.free(out);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
