---
name: finishing-a-development-branch
description: Protokol akhir pekerjaan branch — pastikan bersih, pilih integrasi (merge/squash/PR), dan rapikan branch lokal; jangan paksa push.
triggers: ["selesaikan branch", "finishing branch", "rapikan branch", "setelah merge"]
tools: [shell]
version: 1
status: draft
---

## Tujuan

Mengakhiri pekerjaan branch dengan rapi (parity superpowers:finishing-a-development-branch)
tanpa meninggalkan sampah atau memaksa integrasi.

## Kapan dipakai

- Pekerjaan branch selesai dan sudah/belum di-merge.

## Langkah

1. Verifikasi final: test/analyze hijau; tidak ada file sisa (build artifact,
   pubspec.lock tak sengaja) yang ter-stage.
2. Tanyakan/ikuti kebiasaan repo: squash-merge, merge commit, atau PR.
3. Setelah ter-merge: hapus branch lokal (`git branch -d`) — remote branch
   biarkan proses repo yang menghapus.
4. Bila push ditolak branch protection: laporkan error persisnya, JANGAN
   paksa (`--force` dilarang).

## Kegagalan umum

- Force-push untuk "beres-beres" → merusak riwayat orang lain.
- Menghapus branch remote milik proses/session lain.
