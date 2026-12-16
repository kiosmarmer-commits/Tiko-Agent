---
name: pr-review
description: Review PR dengan hasil actionable — temuan diurutkan berdasarkan dampak, tiap temuan punya lokasi kode dan saran konkret.
triggers: ["review pr", "review pull request", "cek pr", "temuan review"]
tools: [shell, read_file, web_fetch]
version: 1
status: draft
---

## Tujuan

Review PR fungsional (parity community pr-review): membedakan blocker dari selera,
setiap temuan bisa dieksekusi.

## Kapan dipakai

- Diminta menilai PR/diff sebelum merge.

## Langkah

1. Pahami tujuan PR dari deskripsi sebelum membaca kode.
2. Baca diff utuh sekali tanpa berkomentar; baru telaah per file.
3. Prioritaskan temuan: kebenaran/bug > keamanan > kinerja > gaya.
4. Tiap temuan: file:line + apa masalahnya + saran perbaikan konkret.
5. Bila tidak ada blocker, katakan jelas boleh merge; jangan mengada-ada nit.

## Kegagalan umum

- Nit gaya tanpa mengecek logika yang salah.
- "LGTM" tanpa membaca diff utuh.
