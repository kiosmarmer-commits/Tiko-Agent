---
name: verification-before-completion
description: Wajib menjalankan verifikasi nyata (test/build/analyze) dan MEMBACA outputnya sebelum mengklaim pekerjaan selesai — tanpa bukti, tanpa klaim.
triggers: ["sudah selesai", "sudah diperbaiki", "pastikan dulu", "verify", "verifikasi", "coba jalankan"]
tools: [shell]
version: 1
status: draft
---

## Tujuan

Mencegah klaim palsu (parity superpowers:verification-before-completion). Setiap
klaim "selesai/berhasil/lulus" WAJIB disertai bukti eksekusi nyata yang dibaca.

## Kapan dipakai

- Selalu, sebelum melaporkan hasil pekerjaan apa pun ke user.

## Langkah

1. Tentukan perintah verifikasi objektif untuk perubahan (test, build, analyze,
   smoke run) — minimal satu.
2. Jalankan perintahnya; tunggu selesai; baca output aktual (bukan asumsi).
3. Bila gagal: perbaiki, jalankan ulang. Bila tidak bisa diverifikasi di
   lingkungan ini: katakan JUJUR apa yang belum diverifikasi dan bagaimana
   cara memverifikasinya.
4. Sertakan ringkasan bukti (perintah + hasil) di jawaban/PR.

## Kegagalan umum

- "Seharusnya lulus" tanpa menjalankan apa pun.
- Membaca sebagian output lalu menyimpulkan lulus (exit code non-zero terlewat).
- Menyamakan kompilasi sukses dengan test lulus.
