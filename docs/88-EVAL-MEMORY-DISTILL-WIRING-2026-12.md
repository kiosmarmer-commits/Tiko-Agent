# 88 — Wiring CLI `eval memory` (GAP-6) & `eval distill` (GAP-7) — 2026-12

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Menutup dua item terbuka terakhir di checklist docs/63 §3: modulnya sudah ada
di `agent_core` sejak docs/42 tetapi belum ter-wiring ke CLI.

## 1. GAP-6 — `tiko eval memory --questions q.jsonl [--topk N]`

Menjalankan subset **LongMemEval-style** via `runLongMemEval` (agent_core):
retrieval memori runtime (`OwnerScopedMemoryStore.searchForOwner` bila
tersedia, fallback `search`) → jawaban terbatas-konteks via provider aktif →
pencocokan jawaban dinormalisasi.

- Input: JSONL `{id, question, answer}`.
- LLM: `rt.auxiliaryLlm()` — **fail-closed** (exit 3) bila provider
  kosong/tidak sehat; tanpa provider angka tidak bisa diukur jujur.
- Output: JSON `{total, correct, accuracy}` + laporan atomik di
  `$dataDir/eval/longmemeval-<ts>.json`.
- Batas jujur: **angka produksi belum dicatat di repo** — docs/24 GAP-6 minta
  angka dari beban kerja nyata; itu diukur operator saat menjalankan command
  ini di runtime dengan provider + memori produksi. Repo tidak memfabrikasi
  angka.

## 2. GAP-7 — `tiko eval distill --trajectory t.jsonl --out d.jsonl`

Membangun **dataset distilasi pertama** dari trajectory produksi via
`distillTrajectories` (agent_core, `harness-aware-stepwise-v1`): filter turn
gagal/kosong, buang duplikat, clip sisi panjang (`maxCharsPerSide` default
8000), JSONL deterministik `{instruction, response, tools_used, harness,
distillation}`.

- Logika CLI diekstrak ke `apps/tiko/lib/eval_distill_cli.dart`
  (`runEvalDistill`) agar testable: baris JSON korup dihitung `corrupt` dan
  dilewati (tidak pernah menggagalkan seluruh dataset); tidak ada turn
  diterima → tidak ada file keluaran (`wrote: false`).
- Hubungannya dengan tool lain: `tiko eval harvest` menanen golden eval
  regresi dari trajectory; `tiko batch export` mengekspor trajektori umum;
  `eval distill` khusus dataset fine-tune format `harness-aware-stepwise-v1`.
- Batas jujur: dataset produksi pertama tetap dibuat operator dari data
  nyata (repo tidak menyertakan data user).

## 3. Test

`apps/tiko/test/eval_distill_cli_test.dart` (4): dedup + filter + baris
korup; semua gagal → tanpa file; out dir rekursif; clip `maxCharsPerSide`.
Perilaku `runLongMemEval` sendiri sudah ter-cover test agent_core (docs/42).

## 4. Status checklist docs/63 §3 setelah gelombang ini

- [x] ~~Jalankan subset LongMemEval via `runLongMemEval`; catat angka di
  docs/24 (GAP-6)~~ — **CLI ter-wiring** (halaman ini §1); angka produksi
  diukur operator (jujur: tidak difabrikasi).
- [x] ~~Bangun dataset distilasi pertama dari trajectory produksi
  (`distillTrajectories`, GAP-7)~~ — **CLI ter-wiring** (halaman ini §2);
  dataset pertama dibuat operator.
- Baseline token (`tiko token-baseline` + `tiko bench`) — tetap tugas
  pengukuran host (tidak diubah di gelombang ini).
