import 'package:prediksi/prediksi.dart';
import 'package:test/test.dart';

class _SelaluBeli implements MetodePrediksi {
  @override
  String get nama => 'selalu beli';

  @override
  Sinyal analisis(List<Candle> data) =>
      const Sinyal(metode: 'selalu beli', arah: Arah.beli, skor: 1);
}

class _SelaluJual implements MetodePrediksi {
  @override
  String get nama => 'selalu jual';

  @override
  Sinyal analisis(List<Candle> data) =>
      const Sinyal(metode: 'selalu jual', arah: Arah.jual, skor: -1);
}

List<Candle> candleNaik({int n = 150}) {
  var harga = 100.0;
  final out = <Candle>[];
  for (var i = 0; i < n; i++) {
    harga *= 1.004;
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
  test('ensemble dinamis: bobot = max(0, akurasi - 0.5) + bobotMinimum', () {
    final ens = EnsembleDinamis(
      [_SelaluBeli(), _SelaluJual()],
      jendelaEvaluasi: 6,
      interval: 3,
    );
    ens.analisis(candleNaik());
    final b = ens.bobotTerakhir;

    expect(b[0], closeTo(0.5 + 0.1, 1e-9), reason: 'akurasi 1.0 -> bobot 0.6');
    expect(b[1], closeTo(0.0 + 0.1, 1e-9),
        reason: 'akurasi 0.0 (selalu salah) -> hanya bobot minimum');
    expect(b[0], greaterThan(b[1] * 3));
  });
}
