---
name: systematic-debugging
description: Protokol debugging sistematis — reproduksi dulu, buktikan akar masalah dengan hipotesis yang dapat difalsifikasi, baru perbaiki; dilarang patch simtom.
triggers: ["debug", "root cause", "akar masalah", "kenapa error", "gagal terus", "bug"]
tools: [shell, read_file, grep]
version: 1
status: draft
---

## Tujuan

Menemukan dan memperbaiki AKAR masalah (parity superpowers:systematic-debugging),
bukan simtom. Setiap perbaikan didukung bukti reproduksi sebelum dan sesudah.

## Kapan dipakai

- Test/CI gagal, error tidak terduga, perilaku menyimpang, regresi.

## Langkah

1. Reproduksi: buat perintah/test deterministik yang memunculkan gejala.
   Tidak bisa direproduksi = belum boleh menebak penyebab.
2. Kumpulkan bukti: log, stack trace, diff terkait — baca sebelum berhipotesis.
3. Hipotesis: satu penyebab spesifik yang dapat difalsifikasi ("X bernilai null
   karena Y tidak dipanggil saat Z").
4. Falsifikasi: buktikan hipotesis dengan eksperimen terkecil (print/log/rollback).
5. Perbaiki akar penyebab; jalankan reproduksi + test regresi terkait.
6. Catat pelajaran singkat (penyebab → perbaikan) untuk memori error.

## Kegagalan umum

- Patch simtom (tambah try/catch, null-check buta) tanpa paham penyebab.
- Mengubah banyak hal sekaligus → tidak tahu mana yang memperbaiki.
- Klaim "selesai" tanpa menjalankan reproduksi ulang.
