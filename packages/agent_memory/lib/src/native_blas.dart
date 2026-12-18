import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';

/// Binding FFI opsional ke BLAS (F22, P1): akselerator dot product untuk
/// `BruteForceVectorIndex` — pencarian cosine brute-force memakai SIMD BLAS
/// jauh lebih cepat daripada loop pure Dart saat korpus membesar.
///
/// Kontrak fail-closed:
/// - Bila tidak ada `libopenblas`/`libblas`, [ddot] mengembalikan null dan
///   `BruteForceVectorIndex` memakai jalur pure Dart (hasil sama; BLAS boleh
///   berbeda urutan penjumlahan — toleransi pembulatan uji < 1e-9).
/// - `TIKO_BLAS_PATH` memaksa path tertentu (dipakai test stub).
/// - Library dimuat sekali per proses dan dipakai ulang (tidak ada
///   `DynamicLibrary.open` per panggilan).
///
/// Simbol yang di-bind (antarmuka CBLAS standar, stabil lintas implementasi):
/// `double cblas_ddot(const int N, const double* X, const int incX,
///   const double* Y, const int incY)`.
class NativeBlas {
  NativeBlas._(this._lib);

  final DynamicLibrary _lib;

  late final double Function(int, Pointer<Double>, int, Pointer<Double>, int)
      _ddot = _lib
          .lookup<
              NativeFunction<
                  Double Function(IntPtr, Pointer<Double>, IntPtr,
                      Pointer<Double>, IntPtr)>>('cblas_ddot')
          .asFunction();

  static NativeBlas? _instance;
  static bool _openFailed = false;

  /// True bila BLAS dengan `cblas_ddot` dapat dimuat (cache per proses).
  /// Mencoba memuat saat pertama dipanggil — tanpa ini satu-satunya pemanggil
  /// (`BruteForceVectorIndex`) menggatel dengan `available` sehingga
  /// akselerator tidak pernah aktif.
  static bool get available => _open() != null;

  /// Reset cache ketersediaan (dipakai test).
  static void resetCache() {
    _instance = null;
    _openFailed = false;
  }

  static NativeBlas? _open() {
    if (_instance != null) return _instance;
    if (_openFailed) return null;
    final envPath = Platform.environment['TIKO_BLAS_PATH'];
    final candidates = [
      if (envPath != null && envPath.isNotEmpty) envPath,
      'libopenblas.so.0',
      'libopenblas.so',
      'libblas.so.3',
      'libblas.so',
    ];
    for (final candidate in candidates) {
      try {
        final lib = DynamicLibrary.open(candidate);
        try {
          lib.lookup<NativeFunction>('cblas_ddot');
          return _instance = NativeBlas._(lib);
        } catch (_) {
          // Library ada tapi tanpa cblas_ddot — bukan BLAS yang kompatibel.
          // Lanjut ke kandidat berikutnya. // best-effort
        }
      } catch (_) {
        // Coba kandidat berikutnya. // best-effort
      }
    }
    _openFailed = true;
    return null;
  }

  /// Dot product via BLAS. Null = native tidak tersedia (fallback pure Dart).
  /// Vektor dipacking ke memori native sekali per pemanggilan; ukuran di-clamp
  /// ke panjang terpendek (semantik sama dengan `BruteForceVectorIndex.dot`).
  static double? ddot(List<double> a, List<double> b) {
    final self = _open();
    if (self == null) return null;
    final n = a.length < b.length ? a.length : b.length;
    if (n == 0) return 0.0;
    final x = calloc<Double>(n);
    final y = calloc<Double>(n);
    try {
      for (var i = 0; i < n; i++) {
        x[i] = a[i];
        y[i] = b[i];
      }
      return self._ddot(n, x, 1, y, 1);
    } catch (_) {
      // Kegagalan FFI tidak boleh menjatuhkan proses; fallback pure Dart.
      return null; // best-effort
    } finally {
      calloc.free(x);
      calloc.free(y);
    }
  }
}
