---
name: receiving-code-review
description: Proses feedback review secara teknis — evaluasi setiap komentar, tanggapi yang valid dengan perbaikan, dan tanggapi yang keliru dengan bukti, bukan belaan.
triggers: ["feedback review", "catatan review", "perbaiki komentar", "address feedback"]
tools: [read_file, shell]
version: 1
status: draft
---

## Tujuan

Menindaklanjuti review dengan kepala dingin (parity superpowers:receiving-code-review).

## Kapan dipakai

- Menerima komentar review di PR/diff.

## Langkah

1. Baca SEMUA komentar dulu; kelompokkan: harus diperbaiki / pertanyaan /
   selera (nit).
2. Untuk setiap komentar valid: perbaiki + verifikasi (test tetap hijau).
3. Untuk yang keliru: tanggapi dengan bukti konkret (potongan kode/hasil
   eksekusi), bukan opini.
4. Untuk nit gaya: ikuti konvensi repo; bila konvensi bertentangan, sebut
   konvensinya.
5. Ringkas apa yang diubah sebagai tanggapan atas review.

## Kegagalan umum

- Mengubah semua sesuai komentar tanpa mengevaluasi → regresi.
- Membela perubahan tanpa membaca ulang kodenya dulu.
