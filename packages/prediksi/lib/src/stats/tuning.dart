import '../core/models.dart';
import 'arima.dart';

/// Hasil tuning hyperparameter ARIMA: (p, d) terbaik plus tabel skornya.
class HasilTuningArima {
  final int pTerbaik;
  final int dTerbaik;

  /// Skor = MAE ramalan walk-forward (makin kecil makin baik).
  final double maeTerbaik;

  /// Skor tiap kombinasi (urutan: d naik, p naik).
  final List<(int p, int d, double mae)> tabel;

  const HasilTuningArima({
    required this.pTerbaik,
    required this.dTerbaik,
    required this.maeTerbaik,
    required this.tabel,
  });

  @override
  String toString() =>
      'HasilTuningArima(terbaik ARIMA($pTerbaik,$dTerbaik,0), '
      'MAE ${maeTerbaik.toStringAsFixed(5)})';
}

/// Pemilihan hyperparameter ARIMA(p,d,0) dengan walk-forward.
///
/// Untuk tiap kombinasi (p, d): pada tiap titik uji, model di-fit pada data
/// sampai titik itu lalu meramal [horizon] periode; MAE antara ramalan dan
/// aktual dicatat. Tidak ada kebocoran masa depan. Biaya komputasi naik
/// cepat dengan [maksP] dan [maksD]; jaga tetap kecil.
class TuningArima {
  TuningArima._();

  static HasilTuningArima cari(
    List<Candle> data, {
    int maksP = 3,
    int maksD = 2,
    int horizon = 5,
    int titikUji = 10,
  }) {
    final close = data.map((c) => c.close).toList();
    final tabel = <(int, int, double)>[];
    var bestP = 0, bestD = 0;
    var bestMae = double.infinity;

    for (var d = 0; d <= maksD; d++) {
      for (var p = 0; p <= maksP; p++) {
        if (close.length < d + p + 20 + titikUji) continue;
        final mae = _maeWalkForward(
          close,
          p: p,
          d: d,
          horizon: horizon,
          titikUji: titikUji,
        );
        tabel.add((p, d, mae));
        if (mae < bestMae) {
          bestMae = mae;
          bestP = p;
          bestD = d;
        }
      }
    }
    if (tabel.isEmpty) {
      return HasilTuningArima(
        pTerbaik: 0,
        dTerbaik: 0,
        maeTerbaik: double.nan,
        tabel: const [],
      );
    }
    return HasilTuningArima(
      pTerbaik: bestP,
      dTerbaik: bestD,
      maeTerbaik: bestMae,
      tabel: List<(int, int, double)>.unmodifiable(tabel),
    );
  }

  static double _maeWalkForward(
    List<double> close, {
    required int p,
    required int d,
    required int horizon,
    required int titikUji,
  }) {
    final arima = Arima(p: p, d: d, horizon: horizon);
    final mulai = close.length - titikUji - horizon;
    var jumlah = 0.0;
    var cacah = 0;
    for (var i = mulai; i < close.length - horizon; i++) {
      final latih = close.sublist(0, i + 1);
      final aktual = close[i + horizon];
      final f = arima.ramalkan(latih, langkah: horizon);
      final prediksi = f[horizon - 1];
      if (prediksi.isNaN) continue;
      jumlah += (prediksi - aktual).abs();
      cacah++;
    }
    return cacah == 0 ? double.infinity : jumlah / cacah;
  }
}
