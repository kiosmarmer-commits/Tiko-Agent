---
name: what-could-break
description: Analisis dampak perubahan — telusuri consumer, data tersimpan, dan aturan yang terduplikasi, lalu rancangan cek untuk asumsi paling kritis.
triggers: ["apa yang bisa rusak", "dampak perubahan", "impact analysis", "analisis risiko perubahan"]
tools: [read_file, grep]
version: 1
status: draft
---

## Tujuan

Menemukan kerusakan potensial SEBELUM terjadi (parity community what-could-break):
perubahan kecil bisa merusak jauh dari titik edit.

## Kapan dipakai

- Sebelum merge perubahan yang menyentuh API, skema data, atau perilaku default.

## Langkah

1. Telusuri consumer: siapa yang memanggil/membaca apa yang diubah (grep
   pemanggilan, route, serialisasi).
2. Data tersimpan: apakah format/payload lama masih valid (migrasi, backward
   compat)?
3. Aturan terduplikasi: logika sama di beberapa tempat yang tidak ikut berubah?
4. Pilih asumsi paling kritis; rancang SATU cek konkret (test/monitoring)
   yang akan gagal bila asumsi itu salah.

## Kegagalan umum

- Hanya mengecek happy path pemanggil langsung.
- Lupa data lama yang tersimpan dengan format sebelumnya.
