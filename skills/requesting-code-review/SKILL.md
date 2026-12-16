---
name: requesting-code-review
description: Minta review sebelum merge — sediakan diff, konteks keputusan, dan area yang paling perlu diperiksa; jangan minta review umum "menurutmu bagus tidak".
triggers: ["minta review", "code review", "review dulu sebelum merge", "tolong review"]
tools: [shell]
version: 1
status: draft
---

## Tujuan

Review yang bisa ditindaklanjuti (parity superpowers:requesting-code-review):
reviewer tahu persis apa yang berubah dan kenapa.

## Kapan dipakai

- Sebelum push ke branch bersama/merge, atau user meminta review.

## Langkah

1. Siapkan diff (`git diff <base>...HEAD`) dan ringkas tujuan perubahan.
2. Sebutkan keputusan desain yang dibuat dan alternatifnya yang ditolak.
3. Tandai 1-3 area paling berisiko (konkurensi, keamanan, migrasi data).
4. Sertakan cara verifikasi yang sudah dijalankan + hasilnya.

## Kegagalan umum

- Review tanpa konteks → reviewer menebak dan fokus ke gaya, bukan substansi.
- Menyembunyikan bagian yang berisiko agar review terlihat bersih.
