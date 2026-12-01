import 'dart:ffi';
import 'dart:io';

import 'package:agent_memory/agent_memory.dart';
import 'package:ffi/ffi.dart';
import 'package:test/test.dart';

/// F22 (P1): akselerator BLAS opsional untuk BruteForceVectorIndex —
/// ekuivalensi hasil dengan pure Dart (bila library/stub ada) dan fallback.
void main() {
  test('BruteForceVectorIndex.topK: native atau fallback, hasil konsisten',
      () async {
    final idx = BruteForceVectorIndex();
    await idx.upsert('a', [1.0, 0.0, 0.0], {'tag': 'a'});
    await idx.upsert('b', [0.0, 1.0, 0.0], {'tag': 'b'});
    await idx.upsert('c', [0.9, 0.1, 0.0], {'tag': 'c'});
    final hits = await idx.topK([1.0, 0.0, 0.0], 2);
    expect(hits.first.id, 'a');
    expect(hits.first.score, closeTo(1.0, 1e-9));
    expect(hits.length, 2);
    // Urutan kedua: 'c' lebih dekat ke query daripada 'b' orthogonal.
    expect(hits[1].id, 'c');
  });

  test('NativeBlas.ddot: null atau identik dengan pure Dart (toleransi)',
      () {
    final a = List.generate(64, (i) => (i % 7) - 3.0);
    final b = List.generate(64, (i) => ((i * 3) % 11) - 5.0);
    var pure = 0.0;
    for (var i = 0; i < a.length; i++) {
      pure += a[i] * b[i];
    }
    final native = NativeBlas.ddot(a, b);
    if (native == null) {
      expect(NativeBlas.available, isFalse);
      return;
    }
    expect(NativeBlas.available, isTrue);
    expect(native, closeTo(pure, 1e-9 * (pure.abs() + 1)));
  });

  test('kontrak C cblas_ddot (stub gcc): signature FFI tepat', () async {
    final gcc = await Process.run('which', ['gcc']);
    if (gcc.exitCode != 0) {
      return; // Tanpa gcc — verifikasi kontrak C dilewati.
    }
    final dir = await Directory.systemTemp.createTemp('tiko_stub_blas_');
    addTearDown(() => dir.delete(recursive: true));
    final cFile = File('${dir.path}/stub_blas.c');
    await cFile.writeAsString('''
#include <stddef.h>
/* Stub CBLAS ddot — implementasi referensi naif. */
double cblas_ddot(const int n, const double *x, const int incx,
                  const double *y, const int incy) {
  double s = 0.0;
  for (int i = 0; i < n; i++) {
    s += x[i * (long)incx] * y[i * (long)incy];
  }
  return s;
}
''');
    final soPath = '${dir.path}/libstub_blas.so';
    final build = await Process.run('gcc', [
      '-shared',
      '-fPIC',
      cFile.path,
      '-o',
      soPath,
    ]);
    if (build.exitCode != 0) return;

    final lib = DynamicLibrary.open(soPath);
    final ddot = lib
        .lookup<
            NativeFunction<
                Double Function(IntPtr, Pointer<Double>, IntPtr,
                    Pointer<Double>, IntPtr)>>('cblas_ddot')
        .asFunction<
            double Function(int, Pointer<Double>, int, Pointer<Double>, int)>();
    final x = calloc<Double>(3);
    final y = calloc<Double>(3);
    x[0] = 1.0;
    x[1] = 2.0;
    x[2] = 3.0;
    y[0] = 4.0;
    y[1] = 5.0;
    y[2] = 6.0;
    expect(ddot(3, x, 1, y, 1), 32.0);
    calloc.free(x);
    calloc.free(y);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
