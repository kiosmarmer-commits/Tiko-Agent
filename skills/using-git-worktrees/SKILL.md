---
name: using-git-worktrees
description: Gunakan git worktree untuk mengerjakan tugas terisolasi tanpa mengganggu checkout/branch yang sedang aktif.
triggers: ["worktree", "checkout terpisah", "isolasi branch", "dua tugas paralel"]
tools: [shell]
version: 1
status: draft
---

## Tujuan

Isolasi kerja per tugas (parity superpowers:using-git-worktrees) — build/test satu
tugas tidak mengacaukan direktori kerja tugas lain.

## Kapan dipakai

- Perlu menjalankan test lama sambil mengubah kode, atau dua tugas paralel
  pada repo yang sama.

## Langkah

1. `git worktree add ../<repo>-<slug> -b <branch-slug>` dari root repo utama.
2. Kerjakan tugas di direktori worktree itu; jalankan test di sana.
3. Setelah merge: `git worktree remove ../<repo>-<slug>` dan
   `git worktree prune`.

## Kegagalan umum

- Lupa worktree lama tergantung → hapus/prune setelah selesai.
- Mengedit file repo utama padahal maksudnya bekerja di worktree.
