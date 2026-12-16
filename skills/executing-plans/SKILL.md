---
name: executing-plans
description: Eksekusi rencana implementasi langkah demi langkah dengan checkpoint verifikasi dan pelaporan progres jujur per langkah.
triggers: ["jalankan rencana", "eksekusi plan", "lanjutkan langkah", "execute plan"]
tools: [read_file, write_file, shell]
version: 1
status: draft
---

## Tujuan

Mengeksekusi rencana tertulis dengan disiplin (parity superpowers:executing-plans):
satu langkah selesai + terverifikasi, baru lanjut.

## Kapan dipakai

- Ada rencana implementasi (file atau dari skill writing-plans).

## Langkah

1. Baca rencana penuh; catat langkah saat ini dan kriteria verifikasinya.
2. Kerjakan SATU langkah; jalankan verifikasinya; baca output nyata.
3. Gagal → berhenti, perbaiki langkah itu (bukan melompat). Rencana salah →
   perbarui rencana dulu, baru lanjut.
4. Laporkan progres jujur: langkah selesai/tersisa/blokir + bukti verifikasi.
5. Jangan batalkan pekerjaan user yang tidak disebut rencana.

## Kegagalan umum

- Mengerjakan beberapa langkah sekaligus tanpa verifikasi antar-langkah.
- Melanjutkan ke langkah berikut meski verifikasi langkah ini gagal.
