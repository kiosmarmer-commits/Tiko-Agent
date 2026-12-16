---
name: agent-ops
description: Tool operasional agen berbasis riset eksternal — guardrail pre-flight, validasi pasca-aksi (GoEx), harness evaluasi tool stateful (BFCL/τ²), self-editing memory (MemGPT/Mem0), klien A2A, dan laporan pemakaian.
triggers: ["guardrail", "validasi aksi", "evaluasi tool", "uji tool", "lupa memori", "hapus memori", "perbarui memori", "biaya", "usage", "delegasi", "a2a"]
tools: [guardrail_check, action_validate, tool_eval, memory_update, memory_forget, a2a_send_task, usage_report]
version: 1
status: draft
---

## Tujuan

Membantu agen mengamankan, memverifikasi, dan mengelola operasinya sendiri
menggunakan tool agent-ops yang terdaftar. Semua tool fail-closed dan tanpa
API key.

## Kapan dipakai

- Sebelum memanggil tool berisiko (shell, write_file, sql, http_request,
  git_commit): jalankan `guardrail_check` pada argumen yang akan dikirim.
- Setelah mengubah file: jalankan `action_validate` dengan ekspektasi
  (exists/contains/not_contains/min_bytes); bila gagal, pertimbangkan
  `undo` atau `rollback_checkpoint`.
- Untuk menguji tool buatan `tool_forge`/`tool_maker` atau regresi tool
  bawaan ber-risk `low`: gunakan `tool_eval` (substitusi `{{var}}` dan
  `{{steps.N.field}}` antar-case). Tool ber-risk medium ke atas ditolak.
- Self-editing memori: `memory_search` memberi `id`; `memory_update`
  menulis ulang teks (jadi kandidat pending, bukan tepercaya);
  `memory_forget` menghapus dengan konfirmasi id + teks persis.
- Interop ke agen eksternal yang kompatibel A2A: `a2a_send_task`
  (endpoint harus diizinkan operator; redirect dan host privat diblokir).
- Pertanyaan pemakaian/biaya/anggaran: `usage_report` (sumber sama dengan
  slash command `/usage`).

## Aturan penting

- Hasil `guardrail_check` yang `safe: false` berarti JANGAN mengeksekusi
  call tersebut; perbaiki argumen dulu.
- `memory_forget` butuh `id` DAN teks persis dari `memory_search` — jangan
  menebak-nebak id.
- `tool_eval` hanya mengeksekusi tool ber-risk `low`; jangan mencoba
  membungkus tool berisiko di dalamnya.

## Referensi

- GoEx (arXiv:2404.06921) — post-facto validation, undo.
- MemGPT (arXiv:2310.08560) / Mem0 — self-editing memory ops.
- Berkeley Function-Calling Leaderboard & τ²-Bench — evaluasi tool stateful.
- A2A protocol (a2a-protocol.org) — interop antar-agen.
