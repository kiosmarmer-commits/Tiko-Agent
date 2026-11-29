# 21 — Pedoman & Roadmap: Dataset Training AI Lokal (Implementasi docs/20)

Tanggal: 2026-11-30 · Status dokumen: **Pedoman + roadmap** (fase T0
diimplementasikan di PR ini; T1–T5 terbuka, lihat §5)

## 1. Tujuan

Dokumen ini adalah pedoman operasional dan roadmap implementasi dari rencana di
[docs/20](20-REFERENSI-AI-TRAINING-2026-11-30.md) §3: membuat dataset training
AI **lokal** milik user dari data yang dipelajari agent (trayektori, memori) dan
data yang user tambahkan — **hanya dengan izin eksplisit user**, dapat ditarik,
dan tanpa satu pun langkah yang memerlukan API key.

Prinsip yang mengikat semua fase (kontrak dokumentasi docs/00-INDEX):

1. **Fail-closed** — tanpa consent eksplisit, tidak ada data yang keluar dari
   proses ke dataset.
2. **Default off** — fitur `training_data:` tidak aktif sampai diaktifkan
   eksplisit di config.
3. **Redaksi sebelum apa pun** — secret/PII direduksi (`redactSecretText`)
   sebelum baris pertama masuk dataset; salinan mentah tidak pernah masuk.
4. **Kurasi > kuantitas** (LIMA [14], AlpaGasus [16], FireAct [4]) — filter
   kualitas deterministik + dedupe wajib di setiap build.
5. **Tiko tidak menjadi trainer** — eksekusi training tetap di trainer
   eksternal milik user (MLX, llama.cpp finetune, Unsloth/axolotl); Tiko
   membangun dataset + gerbang eval (docs/20 §6 item 6).
6. **Unlearning nyata** — consent ditarik ⇒ data turunan dihapus + jejak audit
   (TOFU [27]: retrain adapter kecil dari data yang tersisa).

## 2. Komponen yang sudah diimplementasikan (fase T0)

### 2.1 Consent ledger data-training — `TrainingConsentLedger`

| Aspek | Rincian |
|---|---|
| Lokasi | `packages/tiko_runtime/lib/src/training_consent.dart` (part file `tiko_runtime.dart`) |
| Store | `<dataDir>/training_consent.json` (JSON, tulis atomik tmp+rename) |
| Scope | `chat`, `memory`, `files` (scope lain → `ArgumentError`, fail-closed) |
| Default | semua scope **ditolak** bila belum diberi izin |
| Audit | setiap grant/revoke tercatat `{ts, action, scope, actor}`, maks 500 entri terakhir |
| Fail-soft load | file korup ⇒ dianggap tanpa consent (semua scope default ditolak) |
| CLI | `tiko training consent grant\|revoke <scope> [--actor A]`, `tiko training consent status` |
| Test | `TR-1`, `TR-6` (`packages/tiko_runtime/test/training_data_test.dart`) |

Pola konsen mengikuti `PluginConsentStore` (`agent_core/src/plugin_consent.dart`)
dengan tambahan audit log — consent data training bersifat **menusuri** (ia
mengatur pemakaian data, bukan kapabilitas) sehingga butuh jejak yang dapat
diaudit (docs/20 [28] Consent in Crisis).

### 2.2 Dataset builder — `TrainingDatasetBuilder`

| Aspek | Rincian |
|---|---|
| Lokasi | `packages/tiko_runtime/lib/src/training_dataset.dart` (part file) |
| Sumber | `data/trajectories/traj-*.jsonl` (`TrajectoryLogger`) |
| Gerbang | `config.training_data.enabled == true` **dan** consent `chat` — salah satu tidak terpenuhi ⇒ `ArgumentError` |
| Redaksi | `redactSecretText` + cap field 2000 char — sama persis dengan `TrajectoryLogger.exportForTraining`, tanpa duplikasi aturan |
| Skor kualitas | deterministik 0–100 (lihat §2.3) |
| Dedupe | sha256 dari `input\0output` (setelah redaksi+cap); duplikat dibuang |
| Format | `messages` (default, gaya AgentInstruct/AgentOhana [1][2]), `sharegpt` (per-exchange), `dpo` (pasangan preferensi [23]) |
| Manifest | `<out>.manifest.json` — `{generated_at, format, config echo, counts per tahap, sha256, previous_sha256, consent_scopes}` |
| Anti-timpa | CLI menolak menulis ke file output yang sudah ada |
| CLI | `tiko training build --out d.jsonl [--format ...] [--min-quality N] [--include-failures] [--exclude-session ID]` |
| Test | `TR-2`, `TR-3`, `TR-4` |

Format `messages` per baris:

```json
{"id":"tr-<12hex>","source":"trajectory","messages":[
  {"role":"user","content":"…"},
  {"role":"assistant","content":"…"}],
 "tools":["…"],"success":true,"quality":90,"ts":"…"}
```

### 2.3 Skor kualitas deterministik — `trainingQualityScore` (0–100)

| Sinyal | Bobot | Alasan (docs/20) |
|---|---|---|
| `success == true` | +40 | hanya trayektori baik yang diajarkan (eval harvest, STaR [10]) |
| input ≥ 10 char dan output ≥ 20 char | +20 | pasangan bermakna, gaya complexity Deita [15] |
| output tidak terpotong (tanpa `…`) | +15 | konten utuh; output tercap (4000 char) otomatis gugur sinyal ini |
| memakai tool | +10 | sinyal kapabilitas agentic (AgentOhana [2]) |
| `latency_ms` tersedia dan < 30000 | +15 | respons normal, bukan hang |

Deterministik, tanpa LLM, tanpa API key. LLM-judge opsional (Self-Rewarding
[24]) disetujukan T1 dan harus tetap opsional.

### 2.4 Pasangan preferensi DPO

Format `dpo` mengelompokkan entri dengan input identik (pasca-redaksi) dan
menghasilkan `{prompt, chosen, rejected}` hanya bila ada sisi sukses (skor ≥
`min_quality`) **dan** sisi gagal; pasangan tanpa lawan dilewati. Sisi
`rejected` sengaja tidak dikenai ambang kualitas — ia memang contoh negatif
(Agent-FLAN [3]: negative samples menurunkan halusinasi). Test: `TR-4`.
Sumber preferensi user eksplisit (feedback loop P1-8) disetujukan T1 (§5).

### 2.5 Unlearning — `TrainingUnlearning.unlearn`

| Aspek | Rincian |
|---|---|
| Lokasi | `packages/tiko_runtime/lib/src/training_dataset.dart` |
| Semantik T0 | scope `chat` ⇒ dataset + manifest **dihapus** (seluruh dataset T0 bersumber dari trayektori chat); scope `memory`/`files` ⇒ revoke + audit saja (belum ada data sumber itu di dataset) |
| Jejak | baris `{ts, scope, action, previous_sha256, actor}` di-append ke `<dir>/training_unlearn.log` |
| Retrain adapter | di luar Tiko (trainer eksternal); dataset lokal kecil membuat retrain feasible (TOFU [27]) |
| CLI | `tiko training unlearn --scope <scope> --dataset d.jsonl [--actor A]` |
| Test | `TR-5` |

## 3. Cara pakai (alur operasional end-to-end)

```bash
# 0) aktifkan fitur di agent.yaml (default off):
#    training_data:
#      enabled: true
tiko training consent grant chat          # 1) izin eksplisit (fail-closed)
tiko training build --out ds.jsonl        # 2) dataset + manifest (redaksi on)
tiko eval suite ...                       # 3) baseline pre-training (gerbang §4)
# 4) training di trainer eksternal (MLX / llama.cpp / Unsloth, LoRA/QLoRA [21][22])
# 5) pasang adapter hasil training sebagai provider, jalankan ulang eval suite:
#    skor tidak boleh turun
tiko training unlearn --scope chat --dataset ds.jsonl   # kapan pun user menarik izin
```

## 4. Gerbang regresi pasca-training (wajib di setiap iterasi)

Setiap adapter hasil fine-tune yang dipasang kembali sebagai provider wajib
lolos `tiko eval suite` (SWE-bench subset + tool-use API-Bank + RAG golden,
docs/19 §5) dan golden eval (`eval replay --baseline`) dengan skor tidak lebih
rendah dari baseline pre-training. Loop penuh = pola ReST [11]/RAFT [12]:
sample (trayektori) → filter (skor + dedupe) → fine-tune (eksternal) → gate
(eval suite) → iterasi.

## 5. Roadmap fase

| Fase | Isi | Deliverable | Acceptance criteria | Acuan | Status |
|---|---|---|---|---|---|
| **T0** | Consent ledger + dataset builder (messages/sharegpt/dpo) + skor kualitas deterministik + dedupe + manifest sha256 + unlearning + CLI `training` | `training_consent.dart`, `training_dataset.dart`, config `training_data:`, CLI, test TR-1…TR-6 | fail-closed teruji; redaksi teruji; dedupe teruji; manifest hash benar; unlearn menghapus dataset + jejak audit; `dart analyze --fatal-warnings` rc 0 | [27], [28], [15], [16], [4] | **Implemented (opt-in)** — PR ini |
| **T1** | Panen preferensi dari feedback loop P1-8 (user terima/tolak jawaban) → pasangan DPO eksplisit; LLM-judge opsional (off default) sebagai skor tambahan; sumber data `memory`/`files` masuk pipeline dengan scope consent masing-masing | harvester feedback → dpo pairs; opsi `--judge` (butuh provider chat lokal); builder menerima sumber memori/file ber-consent | pasangan hanya dari sesi ber-consent; judge default off; test kontrak baru | [23], [24], [32] | Partial (DPO dari trayektori sudah ada; feedback P1-8 & sumber memory/files belum) |
| **T2** | Kontrak adapter trainer eksternal: spesifikasi format dataset terkunci (versi manifest), panduan MLX/llama.cpp/Unsloth (LoRA/QLoRA), konversi adapter → provider lokal Tiko | `docs` panduan trainer + schema manifest v1 ter-dokumentasi; contoh perintah training per trainer | dataset lulus loader trainer eksternal tanpa transformasi manual; adapter dapat dipasang sebagai provider chat lokal | [21], [22], [30] | Not implemented |
| **T3** | Integrasi otomatis gerbang pasca-training: `eval suite --baseline` menyimpan baseline per adapter, perbandingan skor otomatis, exit non-zero saat regresi | opsi baseline BenchmarkSuite + laporan delta | gate gagal (exit 1) bila skor turun ≥ ambang; teruji dengan fixture | docs/19 §5, [11], [12] | Partial (compareEvalReports + `eval replay --baseline` sudah ada; integrasi suite-baseline belum) |
| **T4** | Opsi privasi lanjutan: DP-SGD dan/atau federated (FedAvg) di sisi trainer eksternal — Tiko hanya menandai dataset yang memenuhi syarat + dokumentasi | flag `sensitive: true` pada manifest + panduan trainer DP/federated | dataset dengan flag sensitif tidak direkomendasikan tanpa DP; dokumentasi jujur tentang batas | [25], [26] | Not implemented |
| **T5** | Skill/workflow induction dari trayektori sukses (Agent Workflow Memory / Voyager-style) sebagai output sekunder pipeline | generator kandidat SOP/skill dari dataset messages berkualitas tinggi | kandidat SOP direview user sebelum aktif; tidak dieksekusi otomatis | [7], [8] | Not implemented |

Catatan jujur tentang batas (docs/20 §6 item 6): Tiko **membangun dataset dan
gerbang eval**; kualitas hasil training ditentukan trainer eksternal, base
model, dan compute lokal user. Tidak ada jaminan peningkatan model dari sisi
Tiko sendiri.

## 6. Referensi

- Rencana & 33 referensi paper/jurnal: [docs/20](20-REFERENSI-AI-TRAINING-2026-11-30.md)
  §3 (pipeline), §5 (tabel referensi — nomor `[n]` di dokumen ini merujuk ke
  tabel tersebut).
- Benchmark internal: [docs/19](19-AUDIT-AWESOME-AGENTS-VERIF-2026-11-29.md) §5.
- Self-learning & eval harvest: [docs/06](06-AGENT-ALGORITMA-SELFLEARNING.md).
- Indeks fitur & kontrak dokumentasi: [docs/00-INDEX](00-INDEX.md).
