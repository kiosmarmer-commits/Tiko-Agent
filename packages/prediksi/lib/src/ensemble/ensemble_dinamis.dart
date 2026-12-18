import 'dart:math' as math;

import '../core/models.dart';
import 'ensemble.dart';

/// Ensemble dengan bobot dinamis berbasis akurasi arah historis.
///
/// Setiap metode dievaluasi walk-forward pada [jendelaEvaluasi] titik
/// terakhir data (metode dipanggil ulang pada data terpotong setiap
/// [interval] candle — mahal untuk metode lambat seperti LSTM). Bobot tiap
/// metode = max(0, akurasiArah - 0.5) + [bobotMinimum], jadi metode yang
/// hanya menebak mendapat bobot minimum, dan yang buruk mendapat nol.
class EnsembleDinamis implements MetodePrediksi {
  final List<MetodePrediksi> metode;

  final int horizon;

  /// Berapa titik evaluasi arah di jendela historis.
  final int jendelaEvaluasi;

  /// Interval antar titik evaluasi (jaga kecepatan).
  final int interval;

  final double bobotMinimum;

  final double ambang;

  final String _nama;

  EnsembleDinamis(
    this.metode, {
    this.horizon = 5,
    this.jendelaEvaluasi = 12,
    this.interval = 5,
    this.bobotMinimum = 0.1,
    this.ambang = 0.2,
    String nama = 'Ensemble Dinamis',
  })  : _nama = nama,
        assert(metode.isNotEmpty),
        assert(jendelaEvaluasi > 0),
        assert(interval > 0);

  @override
  String get nama => _nama;

  /// Bobot terakhir yang dihitung (urutan sama dengan [metode]); kosong
  /// sebelum [analisis] dipanggil.
  List<double> get bobotTerakhir => List<double>.unmodifiable(_bobotTerakhir);
  List<double> _bobotTerakhir = [];

  @override
  Sinyal analisis(List<Candle> data) {
    final bobot = _hitungBobot(data);
    _bobotTerakhir = bobot;

    final sinyalSekarang = [
      for (final m in metode) m.analisis(data),
    ];
    final hasil = Ensemble.gabungkanSinyal(
      sinyalSekarang,
      bobot: bobot,
      ambang: ambang,
      nama: nama,
    );
    final ringkas = [
      for (var i = 0; i < metode.length; i++)
        '${metode[i].nama}=${bobot[i].toStringAsFixed(2)}',
    ].join(', ');
    return Sinyal(
      metode: nama,
      arah: hasil.sinyal.arah,
      skor: hasil.sinyal.skor,
      catatan: 'bobot $ringkas | ${hasil.sinyal.catatan}',
    );
  }

  List<double> _hitungBobot(List<Candle> data) {
    final n = data.length;
    final totalTersedia = (n - horizon - 60) ~/ interval;
    final titik = math.min(jendelaEvaluasi, math.max(0, totalTersedia));

    if (titik < 3) {
      return List<double>.filled(metode.length, bobotMinimum + 0.1);
    }

    final benar = List<double>.filled(metode.length, 0);
    final total = List<double>.filled(metode.length, 0);
    for (var e = 0; e < titik; e++) {
      final i = n - horizon - 1 - e * interval;
      if (i < 60) break;
      final potongan = data.sublist(0, i + 1);
      final aktualNaik = data[i + horizon].close > data[i].close;
      for (var m = 0; m < metode.length; m++) {
        final s = metode[m].analisis(potongan);
        if (s.arah == Arah.tahan) continue;
        total[m]++;
        if ((s.arah == Arah.beli) == aktualNaik) benar[m]++;
      }
    }
    return [
      for (var m = 0; m < metode.length; m++)
        (total[m] >= 3
                ? math.max(0.0, benar[m] / total[m] - 0.5)
                : 0.0) +
            bobotMinimum,
    ];
  }
}
