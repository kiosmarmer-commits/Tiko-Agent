import 'dart:math' as math;

import 'package:prediksi/prediksi.dart';
import 'package:test/test.dart';

List<Candle> candleTren({int n = 150}) {
  final rnd = math.Random(3);
  final out = <Candle>[];
  var harga = 100.0;
  for (var i = 0; i < n; i++) {
    harga *= 1 + 0.004 + (rnd.nextDouble() - 0.5) * 0.004;
    out.add(Candle(
      waktu: DateTime.utc(2026, 1, 1).add(Duration(days: i)),
      open: harga * 0.999,
      high: harga * 1.004,
      low: harga * 0.995,
      close: harga,
      volume: 1000,
    ));
  }
  return out;
}

List<Candle> candleAcak({int n = 150, int benih = 5}) {
  final rnd = math.Random(benih);
  final out = <Candle>[];
  var harga = 100.0;
  for (var i = 0; i < n; i++) {
    harga *= 1 + (rnd.nextDouble() - 0.5) * 0.02;
    out.add(Candle(
      waktu: DateTime.utc(2026, 1, 1).add(Duration(days: i)),
      open: harga * 0.999,
      high: harga * 1.004,
      low: harga * 0.995,
      close: harga,
      volume: 1000,
    ));
  }
  return out;
}

void main() {
  test('regime: data kurang -> tidak diketahui', () {
    final h = const DeteksiRegime().analisis(candleTren(n: 40));
    expect(h.regime, 'tidak diketahui');
  });

  test('regime: hasil valid pada data tren', () {
    final h = const DeteksiRegime().analisis(candleTren());
    expect(['trending', 'ranging'], contains(h.regime));
    expect(['rendah', 'sedang', 'tinggi'], contains(h.volatilitas));
    expect(h.probabilitas, inInclusiveRange(0, 1));
    expect(h.kekuatanTren, inInclusiveRange(0, 1));
    expect(h.catatan, isNotEmpty);
  });

  test('regime: HMM memisahkan cluster volatil di ekor deret', () {
    final rnd = math.Random(7);
    final out = <Candle>[];
    var harga = 100.0;
    for (var i = 0; i < 150; i++) {
      final vol = i < 75 ? 0.002 : 0.03;
      harga *= 1 + (rnd.nextDouble() - 0.5) * 2 * vol;
      out.add(Candle(
        waktu: DateTime.utc(2026, 1, 1).add(Duration(days: i)),
        open: harga * 0.999,
        high: harga * 1.004,
        low: harga * 0.995,
        close: harga,
        volume: 1000,
      ));
    }
    final h = const DeteksiRegime(jendelaVol: 20).analisis(out);
    expect(h.volatilitas, 'tinggi');
  });

  test('volatilitas: EWMA sigma positif + ramalan berikut', () {
    final e = Volatilitas.ewma(candleTren().map((c) => c.close).toList());
    expect(e.sigma, isNotEmpty);
    expect(e.sigma.last, greaterThan(0));
    expect(e.ramalanBerikut.isNaN, isFalse);
  });

  test('volatilitas: GARCH valid, stasioner, ramalan positif', () {
    final g = Volatilitas.garch11(candleTren().map((c) => c.close).toList());
    expect(g.valid, isTrue);
    expect(g.alpha + g.beta, lessThan(1));
    expect(g.ramalanBerikut, greaterThan(0));
    expect(g.volJangkaPanjang.isNaN, isFalse);
  });

  test('volatilitas: GARCH data pendek -> tidak valid', () {
    final g = Volatilitas.garch11(candleAcak(n: 20).map((c) => c.close).toList());
    expect(g.valid, isFalse);
  });

  test('kointegrasi: pasangan kointegrasi terdeteksi', () {
    final rnd = math.Random(9);
    final a = <double>[];
    var hargaA = 100.0;
    final b = <double>[];
    var hargaB = 200.0;
    for (var i = 0; i < 200; i++) {
      hargaA *= 1 + (rnd.nextDouble() - 0.5) * 0.01;
      a.add(hargaA);
      hargaB = hargaA * 2 * (1 + (rnd.nextDouble() - 0.5) * 0.004);
      b.add(hargaB);
    }
    final h = Kointegrasi.analisis(a, b);
    expect(h.hedgeRasio.isNaN, isFalse);
    expect(h.adfT.isNaN, isFalse);
    expect(h.terkointegrasi, isTrue, reason: 'ADF=${h.adfT}');
    expect(h.setengahHidup.isNaN, isFalse);
  });

  test('kointegrasi: data pendek -> NaN', () {
    final h = Kointegrasi.analisis([1, 2, 3], [2, 4, 6]);
    expect(h.hedgeRasio.isNaN, isTrue);
  });

  test('tuning ARIMA: (p,d) terbaik ditemukan dengan MAE terhingga', () {
    final h = TuningArima.cari(candleAcak(n: 120), maksP: 2, maksD: 1);
    expect(h.tabel, isNotEmpty);
    expect(h.maeTerbaik.isNaN, isFalse);
    expect(h.pTerbaik, inInclusiveRange(0, 2));
    expect(h.dTerbaik, inInclusiveRange(0, 1));
  });

  test('regresi logistik: belajar pola linear terpisah', () {
    final x = <List<double>>[];
    final y = <int>[];
    for (var i = 0; i < 60; i++) {
      final naik = i % 2 == 0;
      x.add(naik ? [1.5, 0.5] : [-1.5, -0.5]);
      y.add(naik ? 1 : 0);
    }
    final model = RegresiLogistik(epoch: 200)..latih(x, y);
    expect(model.peluang([1.5, 0.5]), greaterThan(0.8));
    expect(model.peluang([-1.5, -0.5]), lessThan(0.2));
  });

  test('TCN: peluang dalam 0..1 setelah latih singkat', () {
    final rnd = math.Random(11);
    final x = <List<double>>[];
    final y = <int>[];
    for (var i = 0; i < 40; i++) {
      final urutan = <double>[
        for (var t = 0; t < 10; t++) rnd.nextDouble() - 0.5,
      ];
      x.add(urutan);
      y.add(urutan.reduce((a, b) => a + b) > 0 ? 1 : 0);
    }
    final model = TcnBiner(panjangUrutan: 10, saluran: 4, lapis: 1, epoch: 2)
      ..latih(x, y);
    final p = model.peluang(x.first);
    expect(p, inInclusiveRange(0, 1));
  });

  test('metrik lanjutan: profit factor & expectancy', () {
    expect(MetrikLanjutan.profitFactor([0.1, -0.05, 0.2, -0.05]), closeTo(3.0, 1e-9));
    expect(MetrikLanjutan.expectancy([0.1, -0.05]), closeTo(0.025, 1e-9));
    expect(MetrikLanjutan.profitFactor([]).isNaN, isTrue);
  });

  test('metrik lanjutan: deflated sharpe dalam 0..1', () {
    final rnd = math.Random(2);
    final ret = [for (var i = 0; i < 100; i++) (rnd.nextDouble() - 0.5) * 0.02];
    final dsr = MetrikLanjutan.deflatedSharpe(ret, jumlahCoba: 5);
    expect(dsr, inInclusiveRange(0, 1));
  });

  test('metrik lanjutan: stabilitas monte carlo', () {
    final s = MetrikLanjutan.stabilitasMonteCarlo(
      [0.01, -0.02, 0.03, 0.01, -0.01, 0.02, 0.005, 0.01],
      pengulangan: 100,
    );
    expect(s.probUntung, inInclusiveRange(0, 1));
    expect(s.median, greaterThan(0));
    expect(s.p5, lessThan(s.p95));
  });

  test('ensemble dinamis: sinyal + bobot per metode', () {
    final ens = EnsembleDinamis(
      [const AnalisisTeknikal(), const RegresiTren()],
      jendelaEvaluasi: 4,
      interval: 3,
    );
    final s = ens.analisis(candleTren());
    expect(const [Arah.beli, Arah.jual, Arah.tahan], contains(s.arah));
    expect(ens.bobotTerakhir, hasLength(2));
    for (final b in ens.bobotTerakhir) {
      expect(b, greaterThanOrEqualTo(0.1));
    }
  });

  test('on-chain: MVRV, SOPR, NVT, Puell + skor konsensus', () {
    final m = MetrikOnChain.mvrv(3.5, 1.0);
    expect(m.mvrv, closeTo(3.5, 1e-9));
    expect(m.keterangan, contains('panas'));

    final s = MetrikOnChain.sopr(const [
      (hargaKeluar: 90.0, hargaMasuk: 100.0),
      (hargaKeluar: 95.0, hargaMasuk: 100.0),
    ]);
    expect(s.sopr, closeTo(0.925, 1e-9));
    expect(s.keterangan, contains('rugi'));

    final n = MetrikOnChain.nvt(1500.0, 10.0);
    expect(n.nvt, closeTo(150, 1e-9));

    final p = MetrikOnChain.puell([for (var i = 0; i < 60; i++) 10.0]);
    expect(p.puell, closeTo(1.0, 1e-9));

    final skor = MetrikOnChain.skorKonsensus(mvrv: 0.5, sopr: 0.9);
    expect(skor.isNaN, isFalse);
    expect(skor, greaterThan(0));
  });
}
