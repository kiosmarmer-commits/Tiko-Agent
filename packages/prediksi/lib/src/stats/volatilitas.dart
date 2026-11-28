import 'dart:math' as math;

import '../core/math_utils.dart';

/// Estimasi dan ramalan volatilitas (EWMA dan GARCH(1,1)).
///
/// Semua bekerja pada return logaritmik. Keluaran berupa simpangan baku
/// per periode, bukan tahunan; kalikan sqrt(252) untuk harian ke tahunan.
class Volatilitas {
  Volatilitas._();

  /// Volatilitas EWMA (RiskMetrics): sigma2[t] = lambda*sigma2[t-1] +
  /// (1-lambda)*r[t]^2. [lambda] default 0.94 (standar data harian).
  static ({List<double> sigma, double ramalanBerikut}) ewma(
    List<double> harga, {
    double lambda = 0.94,
  }) {
    final r = MathUtils.returnLog(harga);
    if (r.isEmpty) {
      return (sigma: <double>[], ramalanBerikut: double.nan);
    }
    var v = MathUtils.varians(r.sublist(0, math.min(10, r.length)));
    if (v.isNaN || v <= 0) v = 1e-8;
    final sigma = <double>[];
    for (var i = 0; i < r.length; i++) {
      v = lambda * v + (1 - lambda) * r[i] * r[i];
      sigma.add(math.sqrt(v));
    }
    return (sigma: sigma, ramalanBerikut: math.sqrt(v));
  }

  /// Fit GARCH(1,1) dengan maksimum likelihood (grid awal + penyempurnaan
  /// koordinat). Parameter dibatasi agar stasioner (alpha + beta < 1).
  static HasilGarch garch11(List<double> harga, {int iterasi = 40}) {
    final r = MathUtils.returnLog(harga);
    if (r.length < 30) {
      return const HasilGarch(
        omega: double.nan,
        alpha: double.nan,
        beta: double.nan,
        volTerakhir: double.nan,
        ramalanBerikut: double.nan,
        logLikelihood: double.nan,
      );
    }
    final r2 = [for (final x in r) x * x];
    var v = MathUtils.varians(r);
    if (v.isNaN || v <= 0) v = 1e-8;

    // Log-likelihood kondisional: v[i] diprediksi dari r[i-1] dan v[i-1];
    // densitas r[i] dinilai pada v[i].
    double logLik(double om, double al, double be) {
      var vv = v;
      var ll = 0.0;
      for (var i = 1; i < r.length; i++) {
        vv = om + al * r2[i - 1] + be * vv;
        if (vv <= 0) return double.negativeInfinity;
        ll += -0.5 * (math.log(2 * math.pi) + math.log(vv) + r2[i] / vv);
      }
      return ll;
    }

    var bestOm = v * (1 - 0.1 - 0.8), bestAl = 0.1, bestBe = 0.8;
    var bestLl = logLik(bestOm, bestAl, bestBe);
    for (final al in [0.02, 0.05, 0.08, 0.12, 0.2]) {
      for (final be in [0.5, 0.7, 0.8, 0.88, 0.94]) {
        if (al + be >= 0.999) continue;
        final om = v * (1 - al - be);
        if (om <= 0) continue;
        final ll = logLik(om, al, be);
        if (ll > bestLl) {
          bestLl = ll;
          bestOm = om;
          bestAl = al;
          bestBe = be;
        }
      }
    }
    for (var it = 0; it < iterasi; it++) {
      final stepOm = bestOm * 0.1 + 1e-12;
      final stepAl = bestAl * 0.2 + 1e-6;
      final stepBe = bestBe * 0.1 + 1e-6;
      var membaik = false;
      void coba(double om, double al, double be) {
        if (om <= 0 || al < 0 || be < 0 || al + be >= 0.999) return;
        final ll = logLik(om, al, be);
        if (ll > bestLl) {
          bestLl = ll;
          bestOm = om;
          bestAl = al;
          bestBe = be;
          membaik = true;
        }
      }

      coba(bestOm + stepOm, bestAl, bestBe);
      coba(bestOm - stepOm, bestAl, bestBe);
      coba(bestOm, bestAl + stepAl, bestBe);
      coba(bestOm, bestAl - stepAl, bestBe);
      coba(bestOm, bestAl, bestBe + stepBe);
      coba(bestOm, bestAl, bestBe - stepBe);
      if (!membaik) break;
    }

    var vv = v;
    for (var i = 1; i < r.length; i++) {
      vv = bestOm + bestAl * r2[i - 1] + bestBe * vv;
    }
    final ramal = bestOm + (bestAl + bestBe) * vv;

    return HasilGarch(
      omega: bestOm,
      alpha: bestAl,
      beta: bestBe,
      volTerakhir: math.sqrt(vv),
      ramalanBerikut: math.sqrt(math.max(0, ramal)),
      logLikelihood: bestLl,
    );
  }
}

/// Hasil fit GARCH(1,1).
class HasilGarch {
  final double omega;
  final double alpha;
  final double beta;
  final double volTerakhir;
  final double ramalanBerikut;
  final double logLikelihood;

  const HasilGarch({
    required this.omega,
    required this.alpha,
    required this.beta,
    required this.volTerakhir,
    required this.ramalanBerikut,
    required this.logLikelihood,
  });

  bool get valid => !omega.isNaN;

  /// Volatilitas jangka panjang tak bersyarat (sqrt(omega/(1-alpha-beta))).
  double get volJangkaPanjang {
    if (!valid) return double.nan;
    final sisa = 1 - alpha - beta;
    if (sisa <= 0) return double.nan;
    return math.sqrt(omega / sisa);
  }

  @override
  String toString() => valid
      ? 'HasilGarch(omega=${omega.toStringAsFixed(8)}, alpha=${alpha.toStringAsFixed(3)}, beta=${beta.toStringAsFixed(3)}, volBerikut=${ramalanBerikut.toStringAsFixed(5)})'
      : 'HasilGarch(tidak valid)';
}
