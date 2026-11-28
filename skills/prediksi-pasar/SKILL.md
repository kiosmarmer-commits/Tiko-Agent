---
name: prediksi-pasar
description: Analisis prediksi pasar menggunakan metode teknikal, siklus, statistik, ML edukasi, ensemble, backtest, dan manajemen risiko dari paket prediksi.
triggers: ["prediksi", "sinyal", "analisis teknikal", "backtest", "siklus", "benner", "halving", "elliott", "risiko", "stop loss", "kelly", "ensemble", "RSI", "MACD"]
tools: [prediksi_teknikal, prediksi_ensemble, prediksi_siklus, prediksi_backtest, prediksi_risiko, prediksi_lstm, prediksi_monte_carlo, prediksi_arima, prediksi_regime, prediksi_volatilitas, prediksi_kointegrasi, prediksi_tuning, prediksi_logreg, prediksi_tcn, prediksi_ensemble_dinamis, prediksi_onchain, prediksi_fetch_candles, prediksi_fear_greed]
version: 1
status: draft
---

## Tujuan

Memberikan sinyal dan analisis pasar berbasis metode yang dapat dijelaskan (bukan black-box murni),
lalu selalu dilengkapi konteks risiko. Hasilnya adalah **alat analisis/edukasi**, bukan saran keuangan.

## Kapan dipakai

- User meminta prediksi / sinyal / analisis teknikal / backtest / siklus pasar.
- User menanyakan ukuran posisi, stop-loss, atau Kelly.
- Ada data candle (OHLCV) atau user bersedia memakai data contoh.

## Alur kerja yang disarankan

1. **Pastikan data**
   - Jika user memberi daftar harga/candle → pakai langsung.
   - Jika tidak ada data → minta data atau jelaskan bahwa analisis butuh candle; jangan mengarang harga nyata.

2. **Pilih tool**
   - Tidak ada data → `prediksi_fetch_candles` (Binance publik) dulu, lalu lanjutkan
   - Sentimen pasar crypto → `prediksi_fear_greed`
   - Sinyal cepat / multi-metode → `prediksi_ensemble`
   - Multi-metode adaptif → `prediksi_ensemble_dinamis` (bobot dari akurasi historis)
   - Hanya teknikal → `prediksi_teknikal`
   - Hanya siklus waktu → `prediksi_siklus`
   - Evaluasi historis → `prediksi_backtest` (kini dengan profit factor, expectancy, deflated Sharpe, stabilitas Monte Carlo)
   - Ukuran posisi / stop → `prediksi_risiko`
   - Statistik / ramalan deret waktu → `prediksi_arima`
   - Pilih parameter ARIMA → `prediksi_tuning` (walk-forward MAE)
   - Simulasi skenario → `prediksi_monte_carlo` (gbm atau bootstrap)
   - Kondisi pasar → `prediksi_regime` (trending/ranging + volatilitas) — pakai ini dulu untuk memilih metode
   - Ramalan volatilitas → `prediksi_volatilitas` (EWMA/GARCH)
   - Dua aset bergerak bersama → `prediksi_kointegrasi` (pairs/spread)
   - Metrik on-chain → `prediksi_onchain` (MVRV/SOPR/NVT/Puell dari input user)
   - ML sederhana → `prediksi_logreg` (cepat, dapat dijelaskan)
   - ML / deep learning → `prediksi_lstm` (lebih lambat; kurangi epoch jika hanya butuh arah) atau `prediksi_tcn` (lebih cepat)

3. **Sampaikan hasil**
   - Arah (`beli` / `jual` / `tahan`), skor (-1..+1), tingkat kesepakatan (jika ensemble).
   - Catatan singkat dari metode.
   - Selalu sebutkan batasan (data terbatas, metode edukasi, bukan jaminan).

4. **Risiko & kondisi pasar**
   - Setelah sinyal, tawarkan perhitungan stop ATR + ukuran posisi jika relevan.
   - Untuk stop dinamis, pakai `prediksi_volatilitas` (ramalan GARCH).
   - Ingatkan: past performance ≠ future results.

## Format jawaban yang baik

- Ringkas dulu (1–2 kalimat kesimpulan).
- Lalu detail skor / kesepakatan / rincian metode.
- Akhiri dengan peringatan edukasi + tawaran langkah berikutnya (backtest / risiko / data lain).

## Larangan

- Jangan mengklaim prediksi pasti untung.
- Jangan mengeksekusi order / menghubungkan ke exchange tanpa konfirmasi eksplisit user dan tool yang sesuai.
- Jangan mengisi data makro/fundamental fiktif seolah data nyata tanpa memberi tahu user.
