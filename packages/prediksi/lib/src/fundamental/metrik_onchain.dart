/// Metrik on-chain crypto sederhana yang dihitung dari data yang diberikan
/// pengguna/proviver data. Tidak mengambil data jaringan — murni kalkulator.
///
/// Semua metrik bersifat deskriptif/edukasi, bukan saran keuangan.
class MetrikOnChain {
  MetrikOnChain._();

  /// MVRV (Market Value to Realized Value): capPasar / capRealisasi.
  ///
  /// > 1 berarti harga pasar di atas biaya rata-rata pemegang (potensi
  /// untung agrega). Nilai ekstrem (>3 historis di BTC) sering dekat puncak;
  /// < 1 sering dekat dasar. Ambang tergantung aset dan era.
  static ({double mvrv, String keterangan}) mvrv(
    double capPasar,
    double capRealisasi,
  ) {
    if (capRealisasi <= 0 || capPasar <= 0) {
      return (mvrv: double.nan, keterangan: 'input tidak valid');
    }
    final r = capPasar / capRealisasi;
    String ket;
    if (r > 3) {
      ket = 'sangat panas (historis dekat puncak siklus)';
    } else if (r > 2) {
      ket = 'panas';
    } else if (r > 1) {
      ket = 'normal';
    } else {
      ket = 'di bawah biaya rata-rata (historis dekat dasar)';
    }
    return (mvrv: r, keterangan: ket);
  }

  /// SOPR (Spent Output Profit Ratio): harga jual / harga saat koin terakhir
  /// berpindah. Dihitung agregat dari daftar pasangan (hargaKeluar, hargaMasuk).
  ///
  /// < 1 = pemegang rata-rata menjual rugi (sering terjadi saat dasar pasar
  /// bearish); > 1 = untung.
  static ({double sopr, String keterangan}) sopr(
    List<({double hargaKeluar, double hargaMasuk})> transaksi,
  ) {
    if (transaksi.isEmpty) {
      return (sopr: double.nan, keterangan: 'tidak ada transaksi');
    }
    var jumlah = 0.0;
    for (final t in transaksi) {
      if (t.hargaMasuk <= 0) continue;
      jumlah += t.hargaKeluar / t.hargaMasuk;
    }
    if (jumlah.isNaN || transaksi.isEmpty) {
      return (sopr: double.nan, keterangan: 'input tidak valid');
    }
    final r = jumlah / transaksi.length;
    String ket;
    if (r < 0.9) {
      ket = 'penjualan rugi ekstrem (historis dekat dasar)';
    } else if (r < 1) {
      ket = 'dominan rugi';
    } else if (r < 1.05) {
      ket = 'seimbang';
    } else {
      ket = 'dominan untung';
    }
    return (sopr: r, keterangan: ket);
  }

  /// NVT (Network Value to Transactions): capPasar / nilaiTransaksiOnChain
  /// harian rata-rata. Analog P/E untuk jaringan crypto: tinggi = jaringan
  /// dinilai mahal relatif ke pemakaian nyata.
  static ({double nvt, String keterangan}) nvt(
    double capPasar,
    double nilaiTransaksiHarian,
  ) {
    if (nilaiTransaksiHarian <= 0 || capPasar <= 0) {
      return (nvt: double.nan, keterangan: 'input tidak valid');
    }
    final r = capPasar / nilaiTransaksiHarian;
    String ket;
    if (r > 150) {
      ket = 'sangat mahal relatif pemakaian';
    } else if (r > 75) {
      ket = 'mahal';
    } else if (r > 30) {
      ket = 'wajar';
    } else {
      ket = 'murah relatif pemakaian';
    }
    return (nvt: r, keterangan: ket);
  }

  /// Puell Multiple: nilai emisi harian / MA tahunan nilai emisi.
  ///
  /// Rendah (< ~0.5 historis di BTC) = penambang tertekan, sering dekat
  /// dasar; tinggi (> ~4) = tekanan jual penambang besar.
  static ({double puell, String keterangan}) puell(
    List<double> emisiHarian,
  ) {
    if (emisiHarian.length < 30) {
      return (puell: double.nan, keterangan: 'data kurang (butuh >= 30 hari)');
    }
    final hariIni = emisiHarian.last;
    final jendela = emisiHarian.length >= 365
        ? emisiHarian.sublist(emisiHarian.length - 365)
        : emisiHarian;
    final ma = jendela.reduce((a, b) => a + b) / jendela.length;
    if (ma <= 0) {
      return (puell: double.nan, keterangan: 'input tidak valid');
    }
    final r = hariIni / ma;
    String ket;
    if (r < 0.5) {
      ket = 'penambang tertekan (historis dekat dasar)';
    } else if (r > 4) {
      ket = 'emisi tinggi (tekanan jual penambang)';
    } else {
      ket = 'normal';
    }
    return (puell: r, keterangan: ket);
  }

  /// Ringkasan skor -1..1 dari gabungan metrik yang tersedia (NaN diabaikan).
  /// Positif = sinyal kontrarian bullish (pasar murah/tertekan), negatif =
  /// sebaliknya. Ini heuristik sederhana, bukan model teruji.
  static double skorKonsensus({
    double? mvrv,
    double? sopr,
    double? nvt,
    double? puell,
  }) {
    final bagian = <double>[];
    if (mvrv != null && !mvrv.isNaN) {
      bagian.add(_kontrarian(mvrv, 1.0, 3.0));
    }
    if (sopr != null && !sopr.isNaN) {
      bagian.add(_kontrarian(sopr, 1.0, 1.15));
    }
    if (nvt != null && !nvt.isNaN) {
      bagian.add(_kontrarian(nvt, 75.0, 150.0));
    }
    if (puell != null && !puell.isNaN) {
      bagian.add(_kontrarian(puell, 1.0, 4.0, balik: true));
    }
    if (bagian.isEmpty) return double.nan;
    return bagian.reduce((a, b) => a + b) / bagian.length;
  }

  /// Peta nilai ke skor: rendah -> +1 (murah), tinggi -> -1 (mahal).
  /// [balik] untuk metrik yang rendahnya buruk (mis. Puell rendah = bullish
  /// kontrarian, jadi tetap +1 saat rendah — balik dipakai bila maknanya
  /// berkebalikan).
  static double _kontrarian(double v, double rendah, double tinggi,
      {bool balik = false}) {
    final t = ((v - rendah) / (tinggi - rendah)).clamp(0.0, 1.0).toDouble();
    final skor = 1 - 2 * t;
    return balik ? -skor : skor;
  }
}
