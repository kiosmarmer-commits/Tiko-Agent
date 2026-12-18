import 'package:prediksi/prediksi.dart';
import 'package:test/test.dart';

void main() {
  test('sopr: transaksi dengan harga masuk tidak valid dikecualikan dari pembilang dan penyebut', () {
    final s = MetrikOnChain.sopr(const [
      (hargaKeluar: 100.0, hargaMasuk: 100.0),
      (hargaKeluar: 120.0, hargaMasuk: 100.0),
      (hargaKeluar: 50.0, hargaMasuk: 0.0),
    ]);
    expect(s.sopr, closeTo(1.1, 1e-9));
  });

  test('sopr: semua transaksi tidak valid -> NaN', () {
    final s = MetrikOnChain.sopr(const [
      (hargaKeluar: 50.0, hargaMasuk: 0.0),
    ]);
    expect(s.sopr.isNaN, isTrue);
  });

  test('skor konsensus: puell rendah (dekat dasar) = bullish kontrarian', () {
    final skor = MetrikOnChain.skorKonsensus(puell: 0.3);
    expect(skor, greaterThan(0.5));
  });

  test('skor konsensus: puell tinggi (tekanan jual penambang) = bearish', () {
    final skor = MetrikOnChain.skorKonsensus(puell: 5.0);
    expect(skor, lessThan(-0.5));
  });
}
