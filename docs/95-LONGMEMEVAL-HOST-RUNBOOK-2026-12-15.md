# 95 — Runbook LongMemEval di Host (GAP-6) — 2026-12-15

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## 1. Ringkasan

GAP-6 (docs/63 §3): *jalankan subset LongMemEval, catat angka di docs/24*.
Semua modulnya sudah ada sejak docs/42/88; PR ini melengkapi agar
**dapat dijalankan dan direproduksi** oleh operator di host:

1. **Perbaikan bug dispatch CLI**: sejak docs/88, `eval memory --questions`
   selalu return lebih dulu sehingga mode `--fixture` (harness bi-temporal
   deterministik, terdokumentasi docs/24) menjadi tidak terjangkau. Kini
   kedua mode hidup berdampingan: `--questions` (LLM + memori runtime) dan
   `--fixture` (deterministik, tanpa LLM).
2. **`--seed-facts <facts.jsonl>`** (mode `--questions`): menanam fakta
   yang diketahui ke memori runtime (ownerKey `longmemeval`) sebelum eval,
   sehingga benchmark mandiri dan dapat direproduksi — tidak bergantung
   pada isi memori produksi yang selalu berubah. Fail-closed: `seeded == 0`
   → exit 3 tanpa eval. Helper testable: `apps/tiko/lib/eval_memory_cli.dart`.
3. **Fixture contoh di repo** (`eval/fixtures/`):
   - `longmemeval-temporal-demo.json` — mode `--fixture`: 2 sesi, 4 soal
     (knowledge_update / temporal_reasoning / multi_session / abstention).
   - `longmemeval-smoke-facts.jsonl` + `longmemeval-smoke.jsonl` — mode
     `--questions`: 10 fakta + 10 pertanyaan berpasangan.

**Kejujuran**: angka produksi TETAP tidak difabrikasi di repo — tabel
hasil di docs/24 §5 diisi operator setelah menjalankan perintah di host.

## 2. Dua mode `tiko eval memory`

### 2.1 Mode `--fixture` — deterministik, tanpa LLM

```bash
tiko eval memory --fixture eval/fixtures/longmemeval-temporal-demo.json \
  [--floor 75] [--out laporan.json]
```

- Harness: `InMemoryTemporalIndex` (agent_memory) + grader term
  expect/forbid + abstain. Tanpa provider LLM — bisa jalan di CI.
- `--floor P`: exit 1 bila akurasi < P% (gerbang regresi pasca-training).
- **Hasil terukur fixture demo (sandbox, 2026-12-15): 2/4 (50%)** — dua
  kegagalan adalah batasan yang memang terdokumentasi:
  - `knowledge_update` bocor (jawaban berisi PT Lama DAN PT Baru —
    InMemoryTemporalIndex tidak otomatis menyupersede fakta se-subjek;
    pola ini persis kasus TM-8 di test golden);
  - `abstention` selalu ada hit (BM25 mengembalikan tetangga terdekat
    tanpa ambang relevansi).
  Fixture ini justru berguna sebagai **pembeda**: store/mekanisme yang
  mendukung supersede otomatis dan abstain berambang akan mengangkat
  kedua nomor itu. `temporal_reasoning` (point-in-time) dan
  `multi_session` lulus 100%.

### 2.2 Mode `--questions` — LLM + memori runtime (angka produksi)

```bash
tiko eval memory \
  --questions eval/fixtures/longmemeval-smoke.jsonl \
  --seed-facts eval/fixtures/longmemeval-smoke-facts.jsonl \
  --topk 8
```

- Butuh provider LLM aktif (fail-closed exit 3 bila kosong/tidak sehat).
- `--seed-facts` menanam 10 fakta smoke (JSONL `{text, kind?, importance?}`);
  laporan artifact di `$dataDir/eval/longmemeval-<ts>.json` kini membawa
  blok `seed: {seeded, corrupt, failed}` — cek `seeded == 10` sebelum
  memercayai angka.
- Format pertanyaan: JSONL `{id, question, answer}`; pencocokan
  substring ternormalisasi — tulis `answer` sebagai kanonikal sesingkat
  mungkin (mis. `Rina`, bukan kalimat).
- Untuk angka produksi sesungguhnya: ganti fixture smoke dengan
  pertanyaan atas memori produksi nyata (tanpa `--seed-facts`), lalu
  catat di tabel docs/24 §5.

## 3. Prosedur pencatatan angka (operator host)

1. Jalankan mode `--fixture` pada main bersih → baseline harness.
2. Jalankan mode `--questions --seed-facts` dengan provider produksi →
   angka retrieval+LLM end-to-end.
3. Ulangi setelah perubahan memori (mis. setelah wiring A-Mem/multi-hop)
   → bandingkan delta.
4. Isi tabel hasil di docs/24 §5 (tanggal, mode, N soal, akurasi,
   provider, catatan). Jangan ubah definisi soal setelah angka dicatat —
   buat fixture baru bila butuh varian.

## 4. Verifikasi

- `apps/tiko/test/eval_memory_cli_test.dart` — 5 test baru: seed mandiri
  (ownerKey/id/kind/importance), baris korup dihitung corrupt, kegagalan
  upsert dihitung failed, custom ownerKey, konsistensi fixture repo.
- Smoke CLI sandbox: `--fixture` demo → 2/4, laporan JSON lengkap
  (per_type + per_question); `eval memory` tanpa argumen → pesan error
  yang menyebut kedua mode; dispatch `--fixture` kini terjangkau (dulu
  mati — diverifikasi sebelum perbaikan: selalu exit 2 "membutuhkan
  --questions").
- `dart analyze --fatal-warnings` apps/tiko → bersih.
