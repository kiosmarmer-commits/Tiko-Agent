import 'dart:math' as math;

import '../core/math_utils.dart';

/// Hasil analisis kointegrasi Engle-Granger.
class HasilKointegrasi {
  /// Rasio lindung nilai: log(B) - [hedgeRasio] * log(A) (dari regresi OLS).
  final double hedgeRasio;

  /// Konstanta regresi (pada harga log).
  final double konstanta;

  /// Statistik t ADF(lag 1) pada residual.
  final double adfT;

  /// Nilai kritis ADF 5% (tabel Engle-Granger kasus "c").
  final double nilaiKritis5;

  /// Setengah hidup mean-reversion residual (periode); NaN jika divergen.
  final double setengahHidup;

  /// Korelasi Pearson kedua deret.
  final double korelasi;

  /// true jika ADF menolak unit root pada 5% (indikasi kointegrasi).
  bool get terkointegrasi => adfT < nilaiKritis5;

  const HasilKointegrasi({
    required this.hedgeRasio,
    required this.konstanta,
    required this.adfT,
    required this.nilaiKritis5,
    required this.setengahHidup,
    required this.korelasi,
  });

  @override
  String toString() =>
      'HasilKointegrasi(hedge=${hedgeRasio.toStringAsFixed(3)}, '
      'ADF=$adfT vs $nilaiKritis5 -> $terkointegrasi, '
      'setengahHidup=${setengahHidup.toStringAsFixed(1)})';
}

/// Kointegrasi dua deret harga dengan prosedur Engle-Granger (1987).
///
/// Langkah: regresi log(B) terhadap log(A) untuk rasio lindung nilai, uji
/// ADF (lag 1) pada residual, dan estimasi setengah hidup mean-reversion
/// lewat regresi delta-residual terhadap residual lag-1 (Ornstein-Uhlenbeck).
/// Nilai kritis yang dipakai adalah kasus "c" (dengan konstanta) ukuran
/// sampel menengah; untuk uji formal gunakan tabel lengkap.
class Kointegrasi {
  Kointegrasi._();

  /// Nilai kritis ADF Engle-Granger kasus "c" pada 5% (approx untuk n ~ 50-250).
  static const nilaiKritis5 = -3.37;

  static HasilKointegrasi analisis(
    List<double> hargaA,
    List<double> hargaB,
  ) {
    final n = math.min(hargaA.length, hargaB.length);
    if (n < 30) {
      return HasilKointegrasi(
        hedgeRasio: double.nan,
        konstanta: double.nan,
        adfT: double.nan,
        nilaiKritis5: nilaiKritis5,
        setengahHidup: double.nan,
        korelasi: double.nan,
      );
    }
    final a = [for (var i = 0; i < n; i++) math.log(hargaA[i])];
    final b = [for (var i = 0; i < n; i++) math.log(hargaB[i])];

    // OLS b = c + h*a.
    final (c, h) = MathUtils.regresiLinear(a, b);
    final resid = [for (var i = 0; i < n; i++) b[i] - (c + h * a[i])];

    final adfT = _adf(resid);
    final halfLife = _setengahHidup(resid);
    final korr = MathUtils.korelasi(a, b);

    return HasilKointegrasi(
      hedgeRasio: h,
      konstanta: c,
      adfT: adfT,
      nilaiKritis5: nilaiKritis5,
      setengahHidup: halfLife,
      korelasi: korr,
    );
  }

  /// Statistik t ADF dengan 1 lag (model tanpa tren).
  static double _adf(List<double> x) {
    final n = x.length;
    if (n < 10) return double.nan;
    final dx = [for (var i = 1; i < n; i++) x[i] - x[i - 1]];
    final lag = [for (var i = 1; i < n; i++) x[i - 1]];
    final mD = MathUtils.rata(dx);
    final mL = MathUtils.rata(lag);
    var sDl = 0.0, sLl = 0.0;
    for (var i = 0; i < dx.length; i++) {
      sDl += (dx[i] - mD) * (lag[i] - mL);
      sLl += (lag[i] - mL) * (lag[i] - mL);
    }
    if (sLl == 0) return double.nan;
    final p = sDl / sLl;

    var rss = 0.0;
    for (var i = 0; i < dx.length; i++) {
      final e = dx[i] - (mD + p * (lag[i] - mL));
      rss += e * e;
    }
    const k = 1;
    final df = dx.length - k - 1;
    if (df <= 0) return double.nan;
    final se = math.sqrt(rss / df / sLl);
    if (se == 0) return double.nan;
    return p / se;
  }

  /// Setengah hidup mean-reversion: -ln(2)/phi, dengan phi dari regresi
  /// delta-residual terhadap residual lag-1. phi >= 0 berarti divergen.
  static double _setengahHidup(List<double> x) {
    final n = x.length;
    if (n < 10) return double.nan;
    final dx = [for (var i = 1; i < n; i++) x[i] - x[i - 1]];
    final lag = [for (var i = 1; i < n; i++) x[i - 1]];
    final mD = MathUtils.rata(dx);
    final mL = MathUtils.rata(lag);
    var sDl = 0.0, sLl = 0.0;
    for (var i = 0; i < dx.length; i++) {
      sDl += (dx[i] - mD) * (lag[i] - mL);
      sLl += (lag[i] - mL) * (lag[i] - mL);
    }
    if (sLl == 0) return double.nan;
    final phi = sDl / sLl;
    if (phi >= 0) return double.nan;
    return -math.log(2) / phi;
  }
}
