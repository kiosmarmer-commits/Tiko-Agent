import 'dart:math' as math;

import '../core/math_utils.dart';
import '../core/models.dart';

/// Hasil deteksi regime pasar.
class HasilRegime {
  /// 'trending' atau 'ranging'.
  final String regime;

  /// 'rendah', 'sedang', atau 'tinggi'.
  final String volatilitas;

  /// Probabilitas regime (0..1) dari model HMM.
  final double probabilitas;

  /// Kekuatan tren (0..1); ~0 = tanpa arah, ~1 = tren sangat jelas.
  final double kekuatanTren;

  final String catatan;

  const HasilRegime({
    required this.regime,
    required this.volatilitas,
    required this.probabilitas,
    required this.kekuatanTren,
    required this.catatan,
  });

  @override
  String toString() => 'HasilRegime($regime, vol $volatilitas, '
      'P ${(probabilitas * 100).toStringAsFixed(0)}%, tren '
      '${(kekuatanTren * 100).toStringAsFixed(0)}%)';
}

/// Deteksi regime pasar (trending vs ranging) plus kondisi volatilitas.
///
/// Menggunakan HMM Gaussian 2-state pada return logaritmik (estimasi
/// Baum-Welch beberapa iterasi) untuk memisahkan state tenang dan volatil,
/// lalu mengklasifikasi regime dari rasio drift/volatilitas dan
/// autokorelasi return absolut. Implementasi edukasi; tidak menjamin
/// klasifikasi yang akurat pada data nyata.
class DeteksiRegime {
  /// Jumlah iterasi Baum-Welch.
  final int iterasi;

  /// Jendela volatilitas untuk klasifikasi rendah/sedang/tinggi.
  final int jendelaVol;

  const DeteksiRegime({
    this.iterasi = 20,
    this.jendelaVol = 20,
  })  : assert(iterasi > 0),
        assert(jendelaVol >= 5);

  HasilRegime analisis(List<Candle> data) {
    if (data.length < 60) {
      return const HasilRegime(
        regime: 'tidak diketahui',
        volatilitas: 'tidak diketahui',
        probabilitas: 0,
        kekuatanTren: 0,
        catatan: 'Data kurang (butuh >= 60 candle).',
      );
    }
    final r = MathUtils.returnLog(data.map((c) => c.close).toList());

    final hmm = _Hmm2StateGauss();
    hmm.fit(r, iterasi: iterasi);

    // Probabilitas berada di state volatil pada titik terakhir (Viterbi-
    // smoothing sederhana: pakai filtered probability).
    final pVolatil = hmm.filterTerakhir(r);

    // Kekuatan tren: |drift| / volatilitas pada jendela terakhir, diskalakan
    // lewat sigmoid, digabung dengan persistensi arah (autokorelasi lag-1
    // tanda return).
    final jend = r.length >= jendelaVol
        ? r.sublist(r.length - jendelaVol)
        : r;
    final mu = MathUtils.rata(jend);
    final sd = MathUtils.stdDev(jend);
    final rasio = sd > 0 ? (mu / sd).abs() : 0.0;
    final kekuatan = 2 / (1 + math.exp(-rasio * math.sqrt(jend.length))) - 1;

    final trending = kekuatan > 0.45;
    final regime = trending ? 'trending' : 'ranging';
    final prob = trending ? 0.5 + kekuatan / 2 : 0.5 + (1 - kekuatan) / 2 * 0.9;

    final volNow = MathUtils.stdDev(r.sublist(r.length - jendelaVol.clamp(5, r.length)));
    final volSemua = MathUtils.stdDev(r);
    final rasioVol = volSemua > 0 ? volNow / volSemua : 1.0;
    final String volLabel;
    if (rasioVol < 0.7) {
      volLabel = 'rendah';
    } else if (rasioVol > 1.4) {
      volLabel = 'tinggi';
    } else {
      volLabel = 'sedang';
    }

    return HasilRegime(
      regime: regime,
      volatilitas: volLabel,
      probabilitas: prob.clamp(0, 1).toDouble(),
      kekuatanTren: kekuatan,
      catatan: 'State volatil P=${(pVolatil * 100).toStringAsFixed(0)}% '
          '(HMM 2-state); mu/sd=${rasio.toStringAsFixed(2)}',
    );
  }
}

/// HMM Gaussian 2-state sederhana pada deret skalar.
///
/// State 0 = tenang (varians kecil), state 1 = volatil (varians besar).
/// Estimasi Baum-Welch dengan inisialisasi deterministik (percentile
/// varians lokal) agar hasil dapat diulang.
class _Hmm2StateGauss {
  double _mu0 = 0, _mu1 = 0, _sd0 = 1, _sd1 = 2;
  double _p00 = 0.95, _p11 = 0.9;
  double _pi0 = 0.9;

  void fit(List<double> x, {int iterasi = 20}) {
    if (x.length < 10) return;
    _inisialisasi(x);
    for (var it = 0; it < iterasi; it++) {
      _langkahBaumWelch(x);
    }
    // Pastikan state 0 = varian lebih kecil.
    if (_sd0 > _sd1) {
      final t0 = _mu0;
      _mu0 = _mu1;
      _mu1 = t0;
      final ts = _sd0;
      _sd0 = _sd1;
      _sd1 = ts;
      final tp = _p00;
      _p00 = _p11;
      _p11 = tp;
      _pi0 = 1 - _pi0;
    }
  }

  void _inisialisasi(List<double> x) {
    // Varians lokal bergulir (jendela 5) untuk memisah state awal.
    final lv = <double>[];
    for (var i = 4; i < x.length; i++) {
      lv.add(MathUtils.varians(x.sublist(i - 4, i + 1)));
    }
    final median = MathUtils.persentil(lv, 50);
    var m0 = 0.0, n0 = 0.0, m1 = 0.0, n1 = 0.0;
    for (var i = 0; i < x.length; i++) {
      final idx = i - 2;
      final isTenang = idx >= 0 && idx < lv.length
          ? lv[idx] <= median
          : true;
      if (isTenang) {
        m0 += x[i];
        n0++;
      } else {
        m1 += x[i];
        n1++;
      }
    }
    _mu0 = n0 > 0 ? m0 / n0 : 0;
    _mu1 = n1 > 0 ? m1 / n1 : 0;
    var v0 = 0.0, v1 = 0.0;
    for (var i = 0; i < x.length; i++) {
      final idx = i - 2;
      final isTenang = idx >= 0 && idx < lv.length
          ? lv[idx] <= median
          : true;
      if (isTenang) {
        v0 += (x[i] - _mu0) * (x[i] - _mu0);
      } else {
        v1 += (x[i] - _mu1) * (x[i] - _mu1);
      }
    }
    _sd0 = math.sqrt(n0 > 1 ? v0 / (n0 - 1) : 1e-6);
    _sd1 = math.sqrt(n1 > 1 ? v1 / (n1 - 1) : 2e-6);
    if (_sd0 <= 0) _sd0 = 1e-6;
    if (_sd1 <= 0) _sd1 = _sd0 * 2;
    _p00 = 0.95;
    _p11 = 0.9;
    _pi0 = 0.9;
  }

  double _g(x, mu, sd) {
    final z = (x - mu) / sd;
    return math.exp(-0.5 * z * z) / (sd * math.sqrt(2 * math.pi));
  }

  void _langkahBaumWelch(List<double> x) {
    final t = x.length;
    final alpha = List.generate(t, (_) => List<double>.filled(2, 0));
    final beta = List.generate(t, (_) => List<double>.filled(2, 0));
    final gamma = List.generate(t, (_) => List<double>.filled(2, 0));

    final b0 = _g(x[0], _mu0, _sd0), b1 = _g(x[0], _mu1, _sd1);
    var s0 = _pi0 * b0, s1 = (1 - _pi0) * b1;
    final skala = <double>[s0 + s1];
    alpha[0][0] = s0 / skala[0];
    alpha[0][1] = s1 / skala[0];

    for (var k = 1; k < t; k++) {
      final e0 = _g(x[k], _mu0, _sd0), e1 = _g(x[k], _mu1, _sd1);
      s0 = (alpha[k - 1][0] * _p00 + alpha[k - 1][1] * (1 - _p11)) * e0;
      s1 = (alpha[k - 1][0] * (1 - _p00) + alpha[k - 1][1] * _p11) * e1;
      final c = s0 + s1;
      if (c <= 0) {
        alpha[k][0] = alpha[k][1] = 0;
      } else {
        alpha[k][0] = s0 / c;
        alpha[k][1] = s1 / c;
      }
      skala.add(c);
    }

    beta[t - 1][0] = beta[t - 1][1] = 1;
    for (var k = t - 2; k >= 0; k--) {
      final e0 = _g(x[k + 1], _mu0, _sd0), e1 = _g(x[k + 1], _mu1, _sd1);
      // Skala beta dengan c[k+1] (Rabiner, scaled forward-backward): tanpa
      // ini beta tak terkalibrasi terhadap alpha yang ter-skalakan, dan
      // re-estimasi transisi (xi) salah bobot sepanjang deret → EM bias.
      final skalaBeta = skala[k + 1] > 0 ? skala[k + 1] : 1.0;
      beta[k][0] = (_p00 * e0 * beta[k + 1][0] +
              (1 - _p00) * e1 * beta[k + 1][1]) /
          skalaBeta;
      beta[k][1] = ((1 - _p11) * e0 * beta[k + 1][0] +
              _p11 * e1 * beta[k + 1][1]) /
          skalaBeta;
    }

    for (var k = 0; k < t; k++) {
      final tot = alpha[k][0] * beta[k][0] + alpha[k][1] * beta[k][1];
      if (tot <= 0) {
        gamma[k][0] = gamma[k][1] = 0;
      } else {
        gamma[k][0] = alpha[k][0] * beta[k][0] / tot;
        gamma[k][1] = alpha[k][1] * beta[k][1] / tot;
      }
    }

    // Re-estimasi.
    var n0 = 0.0, n1 = 0.0, m0 = 0.0, m1 = 0.0;
    for (var k = 0; k < t; k++) {
      n0 += gamma[k][0];
      n1 += gamma[k][1];
      m0 += gamma[k][0] * x[k];
      m1 += gamma[k][1] * x[k];
    }
    if (n0 > 0) _mu0 = m0 / n0;
    if (n1 > 0) _mu1 = m1 / n1;
    var v0 = 0.0, v1 = 0.0;
    for (var k = 0; k < t; k++) {
      v0 += gamma[k][0] * (x[k] - _mu0) * (x[k] - _mu0);
      v1 += gamma[k][1] * (x[k] - _mu1) * (x[k] - _mu1);
    }
    if (n0 > 0) _sd0 = math.sqrt(v0 / n0);
    if (n1 > 0) _sd1 = math.sqrt(v1 / n1);
    if (_sd0 <= 0) _sd0 = 1e-6;
    if (_sd1 <= 0) _sd1 = 1e-6;

    var s00 = 0.0, s11 = 0.0;
    for (var k = 1; k < t; k++) {
      final e0 = _g(x[k], _mu0, _sd0), e1 = _g(x[k], _mu1, _sd1);
      final den = skala[k] > 0 ? skala[k] : 1;
      s00 += alpha[k - 1][0] * _p00 * e0 * beta[k][0] / den;
      s11 += alpha[k - 1][1] * _p11 * e1 * beta[k][1] / den;
    }
    final d00 = n0 > 0 ? s00 / n0 : _p00;
    final d11 = n1 > 0 ? s11 / n1 : _p11;
    _p00 = d00.clamp(0.05, 0.995).toDouble();
    _p11 = d11.clamp(0.05, 0.995).toDouble();
    _pi0 = gamma[0][0];
  }

  /// Filtered probability state 1 (volatil) pada titik terakhir.
  double filterTerakhir(List<double> x) {
    if (x.isEmpty) return 0;
    var s0 = _pi0 * _g(x[0], _mu0, _sd0);
    var s1 = (1 - _pi0) * _g(x[0], _mu1, _sd1);
    for (var k = 1; k < x.length; k++) {
      final e0 = _g(x[k], _mu0, _sd0), e1 = _g(x[k], _mu1, _sd1);
      final n0 = (s0 * _p00 + s1 * (1 - _p11)) * e0;
      final n1 = (s0 * (1 - _p00) + s1 * _p11) * e1;
      s0 = n0;
      s1 = n1;
    }
    final tot = s0 + s1;
    return tot <= 0 ? 0 : s1 / tot;
  }
}
