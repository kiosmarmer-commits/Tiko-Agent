import 'dart:math' as math;
import 'dart:typed_data';

import 'dasar_ml.dart';

double _sigmoid(double x) =>
    1 / (1 + math.exp(-x.clamp(-30.0, 30.0).toDouble()));

/// TCN (Temporal Convolutional Network) mini untuk klasifikasi biner.
///
/// Arsitektur: [lapis] lapisan konvolusi kausal berdilasi (dilasi 1, 2, 4, ...)
/// dengan kernel 3, bias per saluran, aktivasi ReLU, lalu global average
/// pooling dan lapisan keluaran sigmoid. Masukan [x] adalah urutan yang
/// diratakan: [panjangUrutan] langkah, masing-masing berisi d fitur. Dilatih
/// dengan SGD momentum dan binary cross-entropy.
///
/// Implementasi edukasi: kecil dan lambat dibanding library ML sungguhan dan
/// tidak menjamin hasil bagus pada data pasar.
class TcnBiner implements PengklasifikasiBiner {
  final int panjangUrutan;
  final int saluran;
  final int lapis;
  final int epoch;
  final double lajuBelajar;
  final int benih;

  int _d = 0;
  int _jumlahLapis = 0;
  List<Float64List> _w = [];
  List<Float64List> _b = [];
  List<Float64List> _mw = [];
  List<Float64List> _mb = [];
  Float64List _wo = Float64List(0);
  double _bo = 0;
  double _mwo = 0, _mbo = 0;
  List<double> _rata = [];
  List<double> _sd = [];

  static const int _kernel = 3;

  TcnBiner({
    this.panjangUrutan = 10,
    this.saluran = 8,
    this.lapis = 2,
    this.epoch = 25,
    this.lajuBelajar = 0.01,
    this.benih = 13,
  })  : assert(panjangUrutan > 0),
        assert(saluran > 0),
        assert(lapis > 0),
        assert(epoch > 0);

  int get _totalLapis => _jumlahLapis + 1;

  @override
  void latih(List<List<double>> x, List<int> y) {
    if (x.isEmpty) {
      throw ArgumentError('Data latih kosong');
    }
    if (x.first.length % panjangUrutan != 0) {
      throw ArgumentError(
          'Panjang vektor (${x.first.length}) harus kelipatan panjangUrutan '
          '($panjangUrutan)');
    }
    _d = x.first.length ~/ panjangUrutan;
    _jumlahLapis = lapis;
    final rnd = math.Random(benih);

    _w = [];
    _b = [];
    _mw = [];
    _mb = [];
    for (var l = 0; l < _totalLapis; l++) {
      final masuk = l == 0 ? _d : saluran;
      final w = Float64List(_kernel * saluran * masuk);
      final batas = math.sqrt(6.0 / (masuk + saluran));
      for (var j = 0; j < w.length; j++) {
        w[j] = (rnd.nextDouble() * 2 - 1) * batas;
      }
      _w.add(w);
      _b.add(Float64List(saluran));
      _mw.add(Float64List(w.length));
      _mb.add(Float64List(saluran));
    }
    final batasOut = math.sqrt(6.0 / saluran);
    _wo = Float64List(saluran);
    for (var c = 0; c < saluran; c++) {
      _wo[c] = (rnd.nextDouble() * 2 - 1) * batasOut;
    }
    _bo = 0;
    _mwo = _mbo = 0;

    _rata = List<double>.filled(_d, 0);
    _sd = List<double>.filled(_d, 1);
    for (var j = 0; j < _d; j++) {
      var m = 0.0;
      for (final baris in x) {
        m += baris[j];
      }
      m /= x.length;
      var v = 0.0;
      for (final baris in x) {
        v += (baris[j] - m) * (baris[j] - m);
      }
      final sd = math.sqrt(v / x.length);
      _rata[j] = m;
      _sd[j] = sd == 0 ? 1 : sd;
    }

    for (var it = 0; it < epoch; it++) {
      final idx = List<int>.generate(x.length, (i) => i)..shuffle(rnd);
      for (final i in idx) {
        _latihSatu(x[i], y[i]);
      }
    }
  }

  void _latihSatu(List<double> xs, int label) {
    final hasil = _forward(xs);

    final err = hasil.p - label;
    final t = panjangUrutan;

    // Gradien lapisan keluaran (SGD momentum).
    for (var c = 0; c < saluran; c++) {
      final g = err * hasil.pooled[c];
      _mwo = 0.9 * _mwo + 0.1 * g;
      _wo[c] -= lajuBelajar * _mwo;
    }
    _mbo = 0.9 * _mbo + 0.1 * err;
    _bo -= lajuBelajar * _mbo;

    // dh: gradien terhadap aktivasi lapisan terakhir (dari pooling).
    var dh = List.generate(t, (_) => Float64List(saluran));
    for (var c = 0; c < saluran; c++) {
      final g = err * _wo[c] / t;
      for (var k = 0; k < t; k++) {
        dh[k][c] = g;
      }
    }

    for (var l = _totalLapis - 1; l >= 0; l--) {
      final masuk = l == 0 ? _d : saluran;
      final masukAkt = l == 0 ? hasil.input : hasil.aktivasi[l - 1];
      final pre = hasil.pre[l];
      final dw = Float64List(_w[l].length);
      final db = Float64List(saluran);
      final dMasuk = List.generate(t, (_) => Float64List(masuk));
      final dilasi = _dilasi(l);

      for (var tt = 0; tt < t; tt++) {
        for (var c = 0; c < saluran; c++) {
          if (pre[tt][c] <= 0) continue;
          final g = dh[tt][c];
          if (g == 0) continue;
          db[c] += g;
          for (var k = 0; k < _kernel; k++) {
            final s = tt - k * dilasi;
            if (s < 0) continue;
            for (var i = 0; i < masuk; i++) {
              final wIdx = (k * saluran + c) * masuk + i;
              dw[wIdx] += g * masukAkt[s][i];
              dMasuk[s][i] += g * _w[l][wIdx];
            }
          }
        }
      }

      for (var j = 0; j < _w[l].length; j++) {
        _mw[l][j] = 0.9 * _mw[l][j] + 0.1 * dw[j];
        _w[l][j] -= lajuBelajar * _mw[l][j];
      }
      for (var c = 0; c < saluran; c++) {
        _mb[l][c] = 0.9 * _mb[l][c] + 0.1 * db[c];
        _b[l][c] -= lajuBelajar * _mb[l][c];
      }

      dh = dMasuk;
    }
  }

  int _dilasi(int lapis) => 1 << lapis;

  ({List<Float64List> input, List<List<Float64List>> aktivasi,
      List<List<Float64List>> pre, Float64List pooled, double p}) _forward(
    List<double> xs,
  ) {
    final input = List.generate(
      panjangUrutan,
      (t) {
        final f = Float64List(_d);
        for (var i = 0; i < _d; i++) {
          f[i] = (xs[t * _d + i] - _rata[i]) / _sd[i];
        }
        return f;
      },
    );

    var sekarang = input;
    final aktivasi = <List<Float64List>>[];
    final pre = <List<Float64List>>[];

    for (var l = 0; l < _totalLapis; l++) {
      final masuk = l == 0 ? _d : saluran;
      final dilasi = _dilasi(l);
      final z = List.generate(panjangUrutan, (_) => Float64List(saluran));
      for (var tt = 0; tt < panjangUrutan; tt++) {
        for (var c = 0; c < saluran; c++) {
          var jumlah = _b[l][c];
          for (var k = 0; k < _kernel; k++) {
            final s = tt - k * dilasi;
            if (s < 0) continue;
            for (var i = 0; i < masuk; i++) {
              jumlah += _w[l][(k * saluran + c) * masuk + i] * sekarang[s][i];
            }
          }
          z[tt][c] = jumlah;
        }
      }
      final a = List.generate(panjangUrutan, (tt) {
        final f = Float64List(saluran);
        for (var c = 0; c < saluran; c++) {
          f[c] = z[tt][c] > 0 ? z[tt][c] : 0;
        }
        return f;
      });
      pre.add(z);
      aktivasi.add(a);
      sekarang = a;
    }

    final pooled = Float64List(saluran);
    for (var c = 0; c < saluran; c++) {
      var s = 0.0;
      for (var tt = 0; tt < panjangUrutan; tt++) {
        s += sekarang[tt][c];
      }
      pooled[c] = s / panjangUrutan;
    }
    var zOut = _bo;
    for (var c = 0; c < saluran; c++) {
      zOut += _wo[c] * pooled[c];
    }
    return (
      input: input,
      aktivasi: aktivasi,
      pre: pre,
      pooled: pooled,
      p: _sigmoid(zOut),
    );
  }

  @override
  double peluang(List<double> x) {
    if (_w.isEmpty) return 0.5;
    return _forward(x).p;
  }
}
