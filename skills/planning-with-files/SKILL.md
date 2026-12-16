---
name: planning-with-files
description: Simpan rencana, temuan, dan progres ke file di repo agar pekerjaan panjang bertahan lintas pemadatan konteks dan bisa dilanjutkan sesi lain.
triggers: ["simpan progres", "rencana ke file", "catat temuan", "persist plan"]
tools: [write_file, read_file]
version: 1
status: draft
---

## Tujuan

Pekerjaan panjang tahan konteks (parity community planning-with-files): file adalah
memori kerja, bukan ingatan percakapan.

## Kapan dipakai

- Tugas multi-langkah, multi-sesi, atau sebelum konteks dipadatkan.

## Langkah

1. Simpan satu file kerja per tugas (mis. `docs/plans/<slug>.md`) berisi:
   rencana bernomor, status per langkah, temuan penting, keputusan.
2. Perbarui file SEBELUM konteks habis/kompaksi; tandai langkah aktif.
3. Setelah kompaksi/antar sesi: baca file kerja dulu, baru bertindak.
4. Saat selesai: tandai status akhir + bukti verifikasi di file yang sama.

## Kegagalan umum

- File kerja tidak pernah diperbarui → sesi berikutnya mulai buta.
- Menyimpan rencana hanya di chat → hilang saat konteks dipadatkan.
