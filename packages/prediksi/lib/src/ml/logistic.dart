import 'dart:math' as math;

import 'dasar_ml.dart';

/// Regresi logistik biner dengan regularisasi L2 (ridge).
///
/// Dilatih dengan gradient descent batch penuh + laju konstan. Sederhana,
/// cepat, dan biasanya lebih stabil daripada model non-linear kecil pada
/// data pasar harian. Fitur sebaiknya diskalakan ([Penskala]).
class RegresiLogistik implements PengklasifikasiBiner {
  final double lajuBelajar;
  final int epoch;
  final double lambda;
  final int benih;

  List<double> _w = [];
  double _b = 0;

  RegresiLogistik({
    this.lajuBelajar = 0.1,
    this.epoch = 300,
    this.lambda = 0.01,
    this.benih = 7,
  })  : assert(lajuBelajar > 0),
        assert(epoch > 0),
        assert(lambda >= 0);

  @override
  void latih(List<List<double>> x, List<int> y) {
    if (x.isEmpty) {
      throw ArgumentError('Data latih kosong');
    }
    final d = x.first.length;
    final n = x.length;
    _w = List<double>.filled(d, 0);
    _b = 0;

    for (var it = 0; it < epoch; it++) {
      final gw = List<double>.filled(d, 0);
      var gb = 0.0;
      for (var i = 0; i < n; i++) {
        final p = _sigmoid(_dot(x[i], _w) + _b);
        final err = p - y[i];
        for (var j = 0; j < d; j++) {
          gw[j] += err * x[i][j];
        }
        gb += err;
      }
      for (var j = 0; j < d; j++) {
        _w[j] -= lajuBelajar * (gw[j] / n + lambda * _w[j]);
      }
      _b -= lajuBelajar * gb / n;
    }
  }

  @override
  double peluang(List<double> x) {
    if (_w.isEmpty) return 0.5;
    return _sigmoid(_dot(x, _w) + _b);
  }

  /// Koefisien fitur (urutan sama dengan vektor fitur); berguna untuk
  /// menjelaskan model.
  List<double> get koefisien => List<double>.unmodifiable(_w);

  double get intersep => _b;

  static double _dot(List<double> a, List<double> b) {
    var s = 0.0;
    for (var i = 0; i < a.length && i < b.length; i++) {
      s += a[i] * b[i];
    }
    return s;
  }

  static double _sigmoid(double x) =>
      1 / (1 + math.exp(-x.clamp(-30.0, 30.0).toDouble()));
}
