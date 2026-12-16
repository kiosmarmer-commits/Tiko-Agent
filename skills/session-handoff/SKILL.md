---
name: session-handoff
description: Protokol serah terima antar sesi agent — tulis handoff note ke file berisi konteks, keputusan, sisa pekerjaan, dan perangkap yang diketahui.
triggers: ["handoff", "serah terima sesi", "lanjutkan di sesi baru", "konteks pindah sesi"]
tools: [write_file, read_file]
version: 1
status: draft
---

## Tujuan

Sesi berikutnya produktif dalam satu menit (parity community session-handoff):
tanpa menggali ulang riwayat percakapan.

## Kapan dipakai

- Konteks hampir penuh, sesi berakhir, atau pekerjaan diteruskan agent lain.

## Langkah

1. Tulis handoff note ke file (mis. `HANDOFF.md` atau docs/plans/<slug>.md):
   - Tujuan tugas + status saat ini (sudah/belum, bukti verifikasi).
   - Keputusan penting + alasannya (agar tidak dibuka lagi).
   - Sisa pekerjaan terurut + kriteria selesai.
   - Perangkap yang diketahui (test yang gagal di sandbox, knob config, dll).
2. Sebutkan file/branch/PR terkait dengan path persis.
3. Sesi baru: baca note DULU sebelum menjalankan perintah apa pun.

## Kegagalan umum

- Handoff tanpa status verifikasi → pekerjaan diulang dari nol.
- Keputusan lama dibuka lagi karena tidak dicatat alasannya.
