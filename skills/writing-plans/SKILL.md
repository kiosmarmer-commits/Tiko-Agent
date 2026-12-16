---
name: writing-plans
description: Ubah spesifikasi/kebutuhan menjadi rencana implementasi bertahap dengan checkpoint verifikasi per langkah — ditulis ke file, bukan obrolan saja.
triggers: ["buat rencana", "planning", "pecah jadi langkah", "implementation plan", "rencana implementasi"]
tools: [write_file, read_file]
version: 1
status: draft
---

## Tujuan

Rencana implementasi yang bisa dieksekusi agent lain tanpa konteks percakapan
(parity superpowers:writing-plans): langkah kecil, terverifikasi, berurutan.

## Kapan dipakai

- Tugas > 3 langkah, fitur lintas file, atau user meminta rencana dulu.

## Langkah

1. Tulis rencana ke file (mis. `docs/plans/<slug>.md`): tujuan, konteks,
   asumsi, kriteria selesai.
2. Pecah jadi langkah bernomor; setiap langkah punya (a) perubahan konkret,
   (b) perintah verifikasi, (c) hasil yang diharapkan.
3. Urutkan dari langkah paling mandiri/berdampak; tandai langkah berisiko.
4. Simpan daftar file yang disentuh per langkah agar review mudah.

## Kegagalan umum

- Langkah selebar "implementasikan semuanya" — pecah sampai satu langkah
  bisa diverifikasi dengan satu perintah.
- Rencana tanpa kriteria selesai → eksekusi tak pernah tahu kapan berhenti.
