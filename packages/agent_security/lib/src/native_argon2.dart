import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Binding FFI opsional ke `libargon2` (F22, P0): mempercepat derivasi kunci
/// Argon2id untuk [SecretStore] di perangkat lemah (Termux/laptop lama) —
/// implementasi C ber-SIMD jauh lebih cepat daripada pure Dart.
///
/// Kontrak fail-closed mengikuti pola `SqliteVaultIndex._loadLinux`:
/// - Pemuatan opsional: bila library tidak ditemukan, [deriveKey] mengembalikan
///   null dan pemanggil memakai jalur pure Dart (hasil identik — Argon2id
///   standar deterministik untuk parameter yang sama).
/// - Kandidat nama mengikuti konvensi Debian (`.so.1` runtime-only) dan Termux.
/// - `TIKO_ARGON2_PATH` memaksa path tertentu (dipakai test stub).
///
/// Simbol yang di-bind (ABI stabil sejak rilis 20171019):
/// `int argon2id_hash_raw(uint32 t, uint32 m_kib, uint32 parallelism,
///   const void* pwd, size_t pwdlen, const void* salt, size_t saltlen,
///   void* hash, size_t hashlen)` — return 0 berarti sukses (Argon2_OK).
class NativeArgon2 {
  NativeArgon2._(this._lib);

  final DynamicLibrary _lib;

  static NativeArgon2? _instance;

  late final int Function(int, int, int, Pointer<Uint8>, int, Pointer<Uint8>,
      int, Pointer<Uint8>, int) _hashRaw = _lib
      .lookup<
          NativeFunction<
              Int32 Function(
                  Uint32,
                  Uint32,
                  Uint32,
                  Pointer<Uint8>,
                  IntPtr,
                  Pointer<Uint8>,
                  IntPtr,
                  Pointer<Uint8>,
                  IntPtr)>>('argon2id_hash_raw')
      .asFunction();

  /// True bila `libargon2` dapat dimuat di proses ini (cache sekali per proses).
  static bool get available => _instance != null;

  /// Reset cache ketersediaan (dipakai test).
  static void resetCache() {
    _instance = null;
  }

  static NativeArgon2? _open() {
    // Cache sekali per proses (konsisten dengan NativeBlas._open).
    if (_instance != null) return _instance;
    final envPath = Platform.environment['TIKO_ARGON2_PATH'];
    final candidates = [
      if (envPath != null && envPath.isNotEmpty) envPath,
      'libargon2.so.1',
      'libargon2.so.0',
      'libargon2.so',
    ];
    for (final candidate in candidates) {
      try {
        final lib = DynamicLibrary.open(candidate);
        // Validasi simbol saat load — library yang salah (tanpa
        // argon2id_hash_raw) tidak boleh men-set _instance sehingga
        // [available] melaporkan true palsu.
        lib
            .lookup<
                NativeFunction<
                    Int32 Function(
                        Uint32,
                        Uint32,
                        Uint32,
                        Pointer<Uint8>,
                        IntPtr,
                        Pointer<Uint8>,
                        IntPtr,
                        Pointer<Uint8>,
                        IntPtr)>>('argon2id_hash_raw');
        return _instance = NativeArgon2._(lib);
      } catch (_) {
        // Coba kandidat berikutnya; bila semua gagal, jalur native tidak
        // tersedia dan pemanggil memakai fallback pure Dart. // best-effort
      }
    }
    return null;
  }

  /// Derivasi Argon2id via native. Null = library tidak tersedia atau hash
  /// gagal (pemanggil wajib fallback ke pure Dart — fail-closed).
  ///
  /// [memoryKiB] dalam KiB (OWASP: 19456), [iterations] t_cost, [parallelism]
  /// p_cost. Output dijamin identik dengan implementasi pure Dart.
  static Uint8List? deriveKey(
    String passphrase,
    Uint8List salt, {
    int memoryKiB = 19456,
    int iterations = 2,
    int parallelism = 1,
    int hashLength = 32,
  }) {
    final self = _open();
    if (self == null) return null;
    final pwd = Uint8List.fromList(utf8.encode(passphrase));
    final out = Uint8List(hashLength);
    final pwdPtr = calloc<Uint8>(pwd.isEmpty ? 1 : pwd.length);
    final saltPtr = calloc<Uint8>(salt.isEmpty ? 1 : salt.length);
    final outPtr = calloc<Uint8>(hashLength);
    try {
      if (pwd.isNotEmpty) pwdPtr.asTypedList(pwd.length).setAll(0, pwd);
      if (salt.isNotEmpty) saltPtr.asTypedList(salt.length).setAll(0, salt);
      final rc = self._hashRaw(
        iterations,
        memoryKiB,
        parallelism,
        pwdPtr,
        pwd.length,
        saltPtr,
        salt.length,
        outPtr,
        out.length,
      );
      if (rc != 0) return null;
      return Uint8List.fromList(outPtr.asTypedList(hashLength));
    } catch (_) {
      // Kegagalan FFI tidak boleh menjatuhkan proses; fallback pure Dart.
      return null; // best-effort
    } finally {
      calloc.free(pwdPtr);
      calloc.free(saltPtr);
      calloc.free(outPtr);
    }
  }
}
