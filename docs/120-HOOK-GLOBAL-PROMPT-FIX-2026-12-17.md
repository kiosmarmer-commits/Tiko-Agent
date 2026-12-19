# 120 — Perbaikan Antrean Prompt Hook Global (`_global`) Tidak Tersampaikan

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-17 · Area: `packages/tiko_runtime` · Sifat: bugfix kecil, perilaku sesuai dok yang sudah ada

## Ringkasan

Bug ditemukan saat debugging live daemon (`agentd --api`): handler hook tipe
`prompt` yang dipicu event **tanpa** `session_id` diantrekan ke kunci `_global`,
namun `drainPromptBlock(session.id)` satu-satunya konsumen — sehingga prompt
global **diantrekan, dibatasi 10 entri, lalu dibuang tanpa pernah di-inject**
ke konteks turn mana pun. Komentar dok `_queuePrompt` sudah menyatakan
"fallback `_global` berlaku untuk semua", tetapi implementasi drain tidak
membacanya — celah dok-vs-kode yang lolos karena unit test hanya menguji
jalur per-sesi.

## Akar Masalah

- `event_hooks.dart` `_queuePrompt`: event tanpa `session`/`session_id`
  di-queue ke `_prompts['_global']`.
- `drainPromptBlock(sessionId)`: hanya `_prompts.remove(sessionId)` —
  `_global` tidak pernah dikonsumsi.
- Bukti live: rule prompt ditambah via `POST /v1/hooks`, fire via
  `/v1/hooks/test` → `queued: true`, chat di sesi `openai:default` → marker
  teks hook tidak muncul di konteks/transkrip.

## Perbaikan

- `drainPromptBlock` kini menggabungkan antrean `_global` + antrean per-sesi
  dalam satu blok `[HOOK PROMPT]` (global di depan), sekali-baca atomik:
  sesi yang men-drain lebih dulu mengonsumsi entri global, sesi lain tidak
  menerima ulang (konsisten semantik drain antrean lain — tanpa dobel di
  turn berikutnya, tanpa amplifikasi lintas sesi).
- Dokumen doc-comment diperbarui agar sesuai perilaku.

## Uji Regresi

`packages/tiko_runtime/test/hook_prompt_queue_test.dart` (+2 kasus):
1. Event tanpa session → sesi mana pun yang men-drain menerima blok global;
   drain kedua (sesi lain maupun sesi sama) kosong — sekali konsumsi.
2. Global + per-sesi digabung dalam satu blok, urutan global di depan.

Hasil: 7/7 lulus; `dart analyze` pada file yang diubah: bersih.

## Batasan

- Semantik "berlaku untuk semua" dipilih sebagai sekali-konsumsi-oleh-sesi-
  berikutnya (bukan disi ulang ke setiap sesi): mencegah amplifikasi prompt
  ke banyak sesi sekaligus dan tetap memenuhi tujuan dok (prompt global
  sampai ke konteks). Bila nanti dibutuhkan broadcast per-sesi, itu fitur
  baru terpisah.
- Antrean global tetap dibatasi 10 entri (cap paling-lama-dibuang yang sudah
  ada).
