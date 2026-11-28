import 'dart:math' as math;

import '../core/math_utils.dart';
import '../risiko/manajemen_risiko.dart';

/// Metrik evaluasi lanjutan untuk hasil backtest.
///
/// Semua metrik murni deskriptif: membantu menilai apakah hasil strategi
/// punya edge yang masuk akal, bukan jaminan hasil nyata.
class MetrikLanjutan {
  MetrikLanjutan._();

  /// Bruto untung / bruto rugi dari daftar return transaksi. NaN jika tidak
  /// ada transaksi rugi (mis. semua untung).
  static double profitFactor(List<double> imbal) {
    var untung = 0.0, rugi = 0.0;
    for (final r in imbal) {
      if (r > 0) {
        untung += r;
      } else {
        rugi += -r;
      }
    }
    if (rugi == 0) return untung > 0 ? double.infinity : double.nan;
    return untung / rugi;
  }

  /// Rata-rata hasil per transaksi (dalam proporsi modal).
  static double expectancy(List<double> imbal) {
    if (imbal.isEmpty) return double.nan;
    return imbal.reduce((a, b) => a + b) / imbal.length;
  }

  /// Deflated Sharpe Ratio (Bailey & Lopez de Prado, 2014) versi sederhana.
  ///
  /// Mengoreksi Sharpe strategi karena adanya [jumlahCoba] konfigurasi yang
  /// dicoba (data snooping). Sharpe dihitung per periode lalu dibandingkan
  /// dengan Sharpe maksimum yang diharapkan muncul karena kebetulan.
  /// Nilai > ~0.95 berarti Sharpe signifikan setelah koreksi.
  /// Asumsi: return i.i.d.; [periodePerTahun] hanya dokumentasi frekuensi.
  static double deflatedSharpe(
    List<double> returnPeriode, {
    int jumlahCoba = 1,
    int periodePerTahun = 252,
  }) {
    final n = returnPeriode.length;
    if (n < 3 || jumlahCoba < 1) return 0;
    final sr = ManajemenRisiko.sharpe(returnPeriode, periodePerTahun: 1);
    final skew = _skewness(returnPeriode);
    final kurt = _kurtosis(returnPeriode);
    final vSr =
        (1 - skew * sr + (kurt - 1) / 4 * sr * sr) / (n - 1);
    final sigmaSr = math.sqrt(vSr.clamp(1e-12, double.infinity));

    final double sr0;
    if (jumlahCoba <= 1) {
      sr0 = 0;
    } else {
      const gamma = 0.5772156649015329;
      final z1 = _invNorm(1 - 1 / jumlahCoba);
      final z2 = _invNorm(1 - 1 / (jumlahCoba * math.e));
      sr0 = sigmaSr * ((1 - gamma) * z1 + gamma * z2);
    }
    return _normCdf((sr - sr0) / sigmaSr);
  }

  /// Uji stabilitas ekuitas dengan Monte Carlo: acak urutan return periode
  /// lalu lihat sebaran ekuitas akhir. Mengukur seberapa besar hasil
  /// bergantung pada "urutan keberuntungan".
  static HasilStabilitas stabilitasMonteCarlo(
    List<double> returnPeriode, {
    double modalAwal = 1.0,
    int pengulangan = 500,
    int benih = 42,
  }) {
    if (returnPeriode.length < 5 || pengulangan < 1) {
      return const HasilStabilitas(
        p5: double.nan,
        median: double.nan,
        p95: double.nan,
        probUntung: double.nan,
      );
    }
    final rnd = math.Random(benih);
    final akhir = <double>[];
    for (var k = 0; k < pengulangan; k++) {
      final acak = [...returnPeriode]..shuffle(rnd);
      var e = modalAwal;
      for (final r in acak) {
        e *= 1 + r;
      }
      akhir.add(e);
    }
    akhir.sort();
    double pct(double p) => akhir[(p * (akhir.length - 1)).round()];
    final untung = akhir.where((e) => e > modalAwal).length / akhir.length;
    return HasilStabilitas(
      p5: pct(0.05),
      median: pct(0.5),
      p95: pct(0.95),
      probUntung: untung,
    );
  }

  static double _skewness(List<double> x) {
    final m = MathUtils.rata(x);
    final sd = MathUtils.stdDev(x);
    if (sd == 0 || x.length < 3) return 0;
    var s = 0.0;
    for (final v in x) {
      s += math.pow((v - m) / sd, 3);
    }
    return s / x.length;
  }

  static double _kurtosis(List<double> x) {
    final m = MathUtils.rata(x);
    final sd = MathUtils.stdDev(x);
    if (sd == 0 || x.length < 4) return 3;
    var s = 0.0;
    for (final v in x) {
      s += math.pow((v - m) / sd, 4);
    }
    return s / x.length;
  }

  /// Inverse normal CDF (Acklam approximation, cukup untuk edukasi).
  static double _invNorm(double p) {
    final a = [
      -3.969683028665376e+01, 2.209460984245205e+02,
      -2.759285104469687e+02, 1.383577518672690e+02,
      -3.066479806614716e+01, 2.506628277459239e+00,
    ];
    final b = [
      -5.447609879822406e+01, 1.615858368580409e+02,
      -1.556989798598866e+02, 6.680131188771972e+01,
      -1.328068155288572e+01,
    ];
    final c = [
      -7.784894002430293e-03, -3.223964580411365e-01,
      -2.400758277161838e+00, -2.549732539343734e+00,
      4.374664141464968e+00, 2.938163982698783e+00,
    ];
    final d = [
      7.784695709041462e-03, 3.224671290700398e-01,
      2.445134137142996e+00, 3.754408661907416e+00,
    ];
    final pRendah = 0.02425;
    final pTinggi = 1 - pRendah;
    double q, r;
    if (p < pRendah) {
      q = math.sqrt(-2 * math.log(p));
      return (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q +
                  c[5]) /
              ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
    } else if (p <= pTinggi) {
      q = p - 0.5;
      r = q * q;
      return (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r +
                  a[5]) *
              q /
              (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r +
                  1);
    } else {
      q = math.sqrt(-2 * math.log(1 - p));
      return -(((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q +
                  c[5]) /
              ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
    }
  }

  static double _normCdf(double x) {
    return 0.5 * (1 + _erf(x / math.sqrt2));
  }

  static double _erf(double x) {
    // Abramowitz & Stegun 7.1.26.
    final t = 1 / (1 + 0.3275911 * x.abs());
    final y = 1 -
        (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t -
                    0.284496736) *
                t +
            0.254829592) *
            t *
            math.exp(-x * x);
    return x >= 0 ? y : -y;
  }
}

/// Sebaran ekuitas akhir hasil Monte Carlo resampling.
class HasilStabilitas {
  final double p5;
  final double median;
  final double p95;
  final double probUntung;

  const HasilStabilitas({
    required this.p5,
    required this.median,
    required this.p95,
    required this.probUntung,
  });

  @override
  String toString() => 'HasilStabilitas(P5 ${p5.toStringAsFixed(2)}, '
      'median ${median.toStringAsFixed(2)}, P95 ${p95.toStringAsFixed(2)}, '
      'P(untung) ${(probUntung * 100).toStringAsFixed(0)}%)';
}
