# 94 — Runbook Dataset Distilasi Pertama (GAP-7) — 2026-12-15

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## 1. Ringkasan

Menutup sisi tooling GAP-7 (docs/42, docs/88): dataset distilasi pertama
`harness-aware-stepwise-v1` kini punya jalur lengkap dari trajectory
produksi → dataset tervalidasi → split train/val deterministik. **Dataset
nyatanya sendiri harus dibangun di host** (trajectory produksi berisi
percakapan pengguna dan tidak pernah ada di sandbox); PR ini menyediakan
semua perangkatnya plus golden test deterministik.

Baru di PR ini (additive, perilaku lama tidak berubah):

1. **`--dir`** — baca semua `*.jsonl` trajectory terurut path (format
   `TrajectoryLogger` / `exportForTraining` kompatibel `DistillTurn`),
   bukan satu file saja.
2. **`--min-pairs N`** — gerbang kualitas fail-closed: bila pasangan
   diterima < N, **tidak ada file keluaran** dan CLI exit 3 (dataset
   belum layak dilatih — jangan diam-diam pakai dataset kecil).
3. **`--val-ratio R --val-out v.jsonl`** — split train/val deterministik
   (hash FNV-1a atas instruction, tanpa RNG; hasil identik di mesin mana
   pun); file `--out` berisi train, `--val-out` berisi val.
4. **`--validate d.jsonl`** — cek skema per baris (instruction/response
   non-kosong, `tools_used` list, `harness` non-kosong, tag
   `harness-aware-stepwise-v1`) + statistik (valid/invalid/duplikat,
   per-harness, panjang min/median/max); exit 1 bila ada baris invalid.

## 2. Alur di host

### 2.1 Kumpulkan trajectory

Trajectory direkam otomatis oleh `TrajectoryLogger` ke
`<dataDir>/trajectories/traj-YYYY-MM-DD.jsonl` (append-only, satu baris
per turn: `session/input/output/tools/latency_ms/success`).

### 2.2 Ekspor dengan privacy guard

```bash
# Perintah yang sudah ada (help CLI "batch export"): redaksi secret default
# aktif; exclude sesi opt-out per id.
tiko batch export --out data/export/all.jsonl
# alternatif format ShareGPT (satu objek percakapan per sesi):
#   tiko batch export --out data/export/all-sharegpt.jsonl --sharegpt
```

Baris hasil ekspor langsung kompatibel dengan `eval distill` (field
`input/output/tools/success` dibaca; `harness` default `tiko`).

### 2.3 Bangun + gerbang + split

```bash
tiko eval distill \
  --dir data/export \
  --out data/distill/train.jsonl \
  --min-pairs 500 \
  --val-ratio 0.1 \
  --val-out data/distill/val.jsonl
```

- Exit 0: dataset tertulis (`train.jsonl` + `val.jsonl`).
- Exit 3: pasangan diterima < `--min-pairs` → **tidak ada file ditulis**;
  kumpulkan lebih banyak trajectory (turn gagal/kosong/duplikat otomatis
  difilter — angka `skipped`/`corrupt` dilaporkan jujur di laporan JSON).

### 2.4 Validasi sebelum dilatih

```bash
tiko eval distill --validate data/distill/train.jsonl
tiko eval distill --validate data/distill/val.jsonl
```

Keluarkan laporan JSON (`valid/invalid/duplicates/per_harness/panjang`).
Exit 1 = ada baris invalid → perbaiki sumbernya, jangan edit dataset
manual. Target minimal sebelum latihan (rekomendasi, bukan aturan keras):
`invalid = 0`, `duplicates = 0` (dedup sudah di pipeline), ukuran sesuai
`--min-pairs` yang disepakati tim.

### 2.5 Latih / evaluasi

- Format `harness-aware-stepwise-v1` per baris:
  `{instruction, response, tools_used, harness, distillation}` — siap
  dikonversi ke format SFT framework mana pun.
- Untuk konsumsi ShareGPT (satu objek percakapan per sesi), gunakan
  `TrajectoryLogger.exportShareGpt` yang sudah ada.
- Baseline executor murah: bandingkan model hasil distilasi vs
  `tiko eval replay` pada trajectory yang sama (docs/88 §2) — itulah
  ukuran "apakah distilasi ini layak".

## 3. Verifikasi

- `packages/agent_core/test/distill_dataset_test.dart` — 10 test
  (DD-1..DD-9 + fnv1a32): validasi skema, statistik median deterministik,
  duplikat terpisah dari valid, split deterministik & bebas RNG.
- `apps/tiko/test/eval_distill_cli_test.dart` — 9 test lulus (4 lama +
  5 baru): `--dir` multi-file terurut (format TrajectoryLogger),
  gerbang `--min-pairs` gagal (tanpa file, gate false) & lulus,
  split train/val disjoint, validate ok/rusak.
- Smoke CLI end-to-end di sandbox (trajectory sintetis 31 baris, 2 file):
  `--dir --min-pairs 10 --val-ratio 0.1` → 30 diterima, split 26+4,
  `--validate` → 26 valid exit 0; `--min-pairs 500` → exit 3 tanpa file.
- `dart analyze --fatal-warnings`: agent_core, tiko (app) → bersih.
