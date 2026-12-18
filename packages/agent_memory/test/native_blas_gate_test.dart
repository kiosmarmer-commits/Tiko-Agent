import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  test('NativeBlas.available memicu pemuatan library (gate akselerator aktif)', () {
    NativeBlas.resetCache();
    const a = [1.0, 2.0, 3.0];
    const b = [4.0, 5.0, 6.0];
    final viaDdot = NativeBlas.ddot(a, b) != null;

    NativeBlas.resetCache();
    final viaAvailable = NativeBlas.available;

    expect(
      viaAvailable,
      viaDdot,
      reason:
          'available harus mencoba memuat library (cache per proses), bukan '
          'sekadar membaca cache — tanpa itu BruteForceVectorIndex yang '
          'menggatel dengan available tidak pernah memakai BLAS.',
    );
  });
}
