# 21 — Pedoman & Roadmap: Dataset Training AI Lokal (Implementasi docs/20)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-11-30 · Status dokumen: **Pedoman + roadmap** (fase T0–T5
implemented (opt-in) — lihat §5; sisa opsional: judge LLM khusus panen)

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

### 2.6 Panen pasangan DPO dari feedback user (T1) — `_buildFeedbackPairs`

| Aspek | Rincian |
|---|---|
| Lokasi | `training_dataset.dart` (bagian `TrainingDatasetBuilder`) |
| Sumber | ledger self-evolution B4 `<dataDir>/evolution/ledger.jsonl` — mencatat 👍/👎 eksplisit user per turn (LEARN-01/C1) bersama awal 200 char permintaan (`task`) |
| Join | entri trayektori yang input-nya berawalan `task` ledger dipasangkan: feedback `true` → chosen, `false` → rejected; kandidat sama tidak dipakai dua kali |
| Ranking | `reward` ledger — bila skor LLM-judge B4 ada, dipakai 50/50 blend deterministic+judge (persis `TrajectoryRecord.reward`); judge sendiri opt-in di self-evolution, jadi sinyal ini default tidak aktif kecuali diaktifkan di sana |
| Prioritas | pasangan feedback diprioritaskan; pasangan turunan sukses/gagal trayektori (§2.4) yang prompt+chosen+rejected-nya identik dibuang (dedupe lintas sumber) |
| CLI | otomatis: `tiko training build --format dpo` memakai `<dataDir>/evolution/ledger.jsonl` bila ada; override `--feedback-ledger PATH` |
| Judge khusus panen | opsional, **off default**: `--judge` (CLI) / callback `judgePair` memberi skor 0–100 per pasangan via provider chat default (lokal `llamacpp` sah) → field `judge_score` baris pasangan + `judged_pairs` manifest; fail-open (judge error → pasangan tetap ditulis tanpa skor), dibatasi maks 200 pasangan per build (biaya LLM bounded). Test `TR-11` (fail-open) + `TR-12` (cap) |
| Test | `TR-7` |

### 2.7 Sumber memori & file user (T1) — format `text`

Format `text` (continued-pretraining/domain adaptation, bukan pasangan chat —
fakta memori bukan Q/A):

- **Trayektori** → baris `{id, source: "trajectory", text: "User: …\\nAssistant: …", quality}` (tetap lulus skor kualitas + dedupe).
- **Memori** (`--include-memory`, sumber `data/facts.json` format
  `PersistentMemoryStore`) → baris `{id, source: "memory", text, kind,
  importance, confidence}`; hanya fakta `state == 'active'` dengan importance
  ≥ 0.4 (ambang arsip `MemoryArchiver`); wajib consent scope `memory`
  (fail-closed). Test: `TR-8`.
- **File user** (`--file PATH`, boleh berulang) → chunk ±`--file-chunk`
  char (default 800) pada batas spasi/baris; wajib consent scope `files`
  (fail-closed). Test: `TR-9`.

Semua baris tetap melewati redaksi `redactSecretText` + cap + dedupe sha256.

### 2.8 Gerbang regresi pasca-training untuk `eval suite` (T3) — `compareSuiteReports`

| Aspek | Rincian |
|---|---|
| Lokasi | `packages/tiko_runtime/lib/src/benchmark_suite.dart` |
| Metrik | `swebench_score`, `tool_precision_rate`, `rag_precision_at_k`, `rag_recall_at_k` |
| Gate gagal bila | ada metrik yang turun (delta < 0) ATAU section baseline hilang di laporan sekarang (tidak bisa diverifikasi = gagal, fail-closed) |
| CLI | `tiko eval suite ... --baseline report.json` → laporan + blok `comparison` (metrics/delta/regressed/improved/missing_sections/gate_passed); **exit 1** saat gate gagal |
| Test | `SUITE-5` |

### 2.9 Induksi workflow dari trayektori sukses (T5) — `WorkflowInducer`

Output sekunder pipeline: pola urutan tool-call yang berulang di trayektori
sukses dipromosikan menjadi **kandidat** workflow (gaya Agent Workflow Memory
[7] / Voyager [8]), deterministik tanpa LLM.

| Aspek | Rincian |
|---|---|
| Lokasi | `packages/tiko_runtime/lib/src/training_workflow.dart` |
| Gate | fail-closed sama dengan `TrainingDatasetBuilder`: `training_data.enabled=true` **DAN** consent scope `chat` |
| Algoritma | n-gram (n=2..5) dari daftar nama tool per entri trayektori sukses multi-tool (≥2 tool); entri gagal/single-tool dikecualikan; filter `occurrences ≥ min-occurrences` (default 3); ranking `count → panjang → key`; subsumsi: n-gram yang muncul berurutan di dalam kandidat lebih panjang yang sudah dipilih dibuang |
| Batas kandidat | `--max-candidates` (default 20, maks 100) |
| Data minimization | kandidat hanya memuat **nama tool** (sequence, occurrences, sessions, avg_quality) — nilai argumen & isi input/output user **tidak pernah** masuk kandidat |
| Output | JSONL kandidat (`--out`, tolak timpa) `{id: wf-<sha256-12>, source: trajectory, sequence, occurrences, sessions, avg_quality, suggested_name}`; opsional `--emit-skill-md DIR` menulis draft `SKILL.md` (frontmatter gaya `SkillParser`, `status: draft`) |
| Keamanan | kandidat **tidak pernah** auto-registered/eksekusi — aktivasi hanya lewat review user + `tiko skills approve` (docs/06); terpisah dari sintesis skill ber-LLM P1-8 (`SelfLearningEngine`) — induksi ini offline/batch dan hanya statistik pola |
| CLI | `tiko training induce-workflows --out c.jsonl [--min-occurrences N] [--max-candidates N] [--emit-skill-md DIR]`; ArgumentError → exit 2 |
| Test | `training_workflow_test.dart` (TW-1…TW-4: gate fail-closed, n-gram + ranking + subsumsi, data minimization, draft SKILL.md parseable + status draft) |

### 2.10 Antarmuka daemon & GUI (endpoint `/v1/training*` + halaman Training)

Pipeline training dapat dipakai tanpa CLI — dari GUI Flutter dan HTTP API:

| Endpoint | Metode | Perilaku |
|---|---|---|
| `/v1/training` | GET | status consent + config training (`enabled`, `min_quality`, `format`) |
| `/v1/training/consent` | POST | `{action: grant\|revoke, scope, actor}` — scope tidak valid → 400 |
| `/v1/training/build` | POST | `{out, format?, min_quality?, include_failures?, include_memory?, files?, sensitive?}` → hasil build + manifest |
| `/v1/training/induce` | POST | `{out, min_occurrences?, max_candidates?, emit_skill_md?}` → kandidat workflow + jumlah draft SKILL.md |
| `/v1/training/unlearn` | POST | `{scope, dataset, actor?}` → hasil unlearning |

Callback null di `HttpApiServer` → 501 fail-closed (pola endpoint lain);
`ArgumentError` runtime (consent/gate) → 400. Gate + consent tetap
divalidasi penuh di runtime — endpoint hanya pintu antarmuka. Test:
`http_api_training_test.dart` (TRAIN-API-1…3). GUI: halaman **AI training**
(route `training`, section Agents, mode Advanced) — consent chips (grant/
revoke per scope), form build, review kandidat workflow (urutan tool,
occurrences, kualitas rata-rata — review-only, aktivasi tetap lewat
approval skill), form unlearn dengan dialog konfirmasi; i18n en/id; test
`training_view_test.dart`.

## 3. Cara pakai (alur operasional end-to-end)

Atau satu perintah orkestrasi (V2 otonomi, docs/15 §12):

```bash
tiko training cycle [--out FILE] [--format F] [--min-quality N]
                    [--swebench P] [--apibank P] [--rag P]
                    [--trainer-cmd "..."] [--yes]
```

`cycle` menjalankan langkah 1-3 di bawah (build dataset → eval suite baseline →
trainer eksternal opsional) dalam satu siklus di `data/training/cycle-*/`,
lalu mencetak `next_steps` yang jujur: pasang adapter → restart daemon →
gerbang `eval suite --baseline` → unlearn bila menarik izin. `--trainer-cmd`
dipecah argv tanpa shell (metachar ditolak fail-closed) dan wajib `--yes`
(human-in-loop). Tidak ada gerbang yang dilewati — komponen yang sama dengan
langkah manual di bawah.

```bash
# 0) aktifkan fitur di agent.yaml (default off):
#    training_data:
#      enabled: true
tiko training consent grant chat          # 1) izin eksplisit (fail-closed)
tiko training build --out ds.jsonl        # 2) dataset + manifest (redaksi on)
#    opsional (T5): kandidat workflow untuk direview user
#    tiko training induce-workflows --out wf.jsonl --emit-skill-md skills/
#    (review kandidat → tiko skills approve — tidak pernah auto-aktif)
tiko eval suite ... --out baseline.json   # 3) baseline pre-training (gerbang §4)
# 4) training di trainer eksternal (MLX / llama.cpp / Unsloth, LoRA/QLoRA [21][22])
# 5) pasang adapter hasil training sebagai provider, jalankan ulang eval suite:
#    skor tidak boleh turun — exit otomatis 1 saat regresi
tiko eval suite ... --baseline baseline.json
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
| **T1** | Panen preferensi dari feedback loop P1-8 (user terima/tolak jawaban) → pasangan DPO eksplisit; LLM-judge opsional (off default) sebagai skor tambahan; sumber data `memory`/`files` masuk pipeline dengan scope consent masing-masing | harvester feedback → dpo pairs; builder menerima sumber memori/file ber-consent | pasangan hanya dari sesi ber-consent; judge default off; test kontrak baru | [23], [24], [32] | **Implemented (opt-in)** — feedback DPO (TR-7) + memory/files text (TR-8/TR-9); ranking membaurkan skor judge B4 bila diaktifkan di self-evolution; judge khusus panen (`--judge`, off default, fail-open, cap 200 pasangan) implemented — TR-11/TR-12 |
| **T2** | Kontrak adapter trainer eksternal: spesifikasi format dataset terkunci (versi manifest), panduan MLX/llama.cpp/Unsloth (LoRA/QLoRA), konversi adapter → provider lokal Tiko | `docs` panduan trainer + schema manifest v1 ter-dokumentasi; contoh perintah training per trainer | dataset lulus loader trainer eksternal tanpa transformasi manual; adapter dapat dipasang sebagai provider chat lokal | [21], [22], [30] | **Implemented (opt-in)** — skema manifest v1 + panduan trainer (§6.2); tipe provider `llamacpp` (alias OpenAI-compat localhost:8080, tanpa API key) memasang adapter `llama-server` sebagai provider chat; konversi otomatis MLX→GGUF belum (manual via trainer) |
| **T3** | Integrasi otomatis gerbang pasca-training: `eval suite --baseline` menyimpan baseline per adapter, perbandingan skor otomatis, exit non-zero saat regresi | opsi baseline BenchmarkSuite + laporan delta | gate gagal (exit 1) bila skor turun ≥ ambang; teruji dengan fixture | docs/19 §5, [11], [12] | **Implemented** — `compareSuiteReports` + CLI `eval suite --baseline` (exit 1 saat regresi/section hilang; SUITE-5); `eval replay --baseline` sudah lebih dulu ada |
| **T4** | Opsi privasi lanjutan: DP-SGD dan/atau federated (FedAvg) di sisi trainer eksternal — Tiko hanya menandai dataset yang memenuhi syarat + dokumentasi | flag `sensitive: true` pada manifest + panduan trainer DP/federated | dataset dengan flag sensitif tidak direkomendasikan tanpa DP; dokumentasi jujur tentang batas | [25], [26] | **Implemented (opt-in)** — flag `--sensitive` → field manifest `sensitive: true` + kebijakan §6.3 (DP/federated tetap di trainer eksternal) |
| **T5** | Skill/workflow induction dari trayektori sukses (Agent Workflow Memory / Voyager-style) sebagai output sekunder pipeline | generator kandidat SOP/skill dari dataset messages berkualitas tinggi | kandidat SOP direview user sebelum aktif; tidak dieksekusi otomatis | [7], [8] | **Implemented (opt-in)** — `WorkflowInducer` + CLI `training induce-workflows` + draft SKILL.md (TW-1…TW-4) + endpoint `/v1/training/induce` + review UI di halaman Training; deterministik tanpa LLM, hanya nama tool, tidak pernah auto-registered |

Catatan jujur tentang batas (docs/20 §6 item 6): Tiko **membangun dataset dan
gerbang eval**; kualitas hasil training ditentukan trainer eksternal, base
model, dan compute lokal user. Tidak ada jaminan peningkatan model dari sisi
Tiko sendiri.

## 6. Kontrak data trainer eksternal (T2)

### 6.1 Skema manifest v1 (`tiko-training-manifest/1`)

Setiap build menulis `<out>.manifest.json`. Field terkunci (penambahannya
additive; mengubah makna field = naikkan versi):

```json
{
  "generated_at": "2026-11-30T…Z",
  "out": "ds.jsonl",
  "format": "messages|sharegpt|dpo|text",
  "schema": "tiko-training-manifest/1",
  "config": {
    "min_quality": 55, "include_failures": false,
    "max_field_chars": 2000, "redact_secrets": true,
    "exclude_sessions": [],
    "feedback_ledger": "data/evolution/ledger.jsonl",
    "include_memory": false, "files": [], "file_chunk_chars": 800
  },
  "counts": {"read": 0, "consented": 0, "afterFailureFilter": 0,
             "afterQuality": 0, "written": 0},
  "sha256": "<hash isi dataset>",
  "previous_sha256": "<hash build sebelumnya — jejak unlearning>",
  "consent_scopes": {"chat": true, "memory": false, "files": false}
}
```

Untuk format `dpo`, `counts` ditambah `feedback_pairs`; untuk `text` ditambah
`memory_facts` / `file_chunks` sesuai sumber yang dipakai.

### 6.2 Panduan trainer eksternal (LoRA/QLoRA, consumer hardware)

Tiko berhenti di dataset; eksekusi training milik user. Dataset JSONL Tiko
langsung dipakai trainer populer tanpa transformasi manual:

- **MLX (Apple Silicon)** — `mlx_lm.lora --train --data <dir>` dengan file
  `train.jsonl` berisi baris format `messages` Tiko (skema chat MLX menerima
  `messages` per baris); format `dpo` cocok untuk `mlx_lm.dpo`.
- **llama.cpp finetune** — `llama-finetune` menerima chatml/messages JSONL;
  format `sharegpt` Tiko kompatibel dengan konverter `examples/`-nya.
- **Unsloth / axolotl (CUDA)** — dataset `messages`/`sharegpt` dipakai
  langsung sebagai `chat_template` dataset; format `text` untuk
  continued-pretraining (`text` field).

Prasyarat realistis: 500–1.000 baris terkurasi sudah cukup untuk gain nyata
(FireAct [4], LIMA [14]); hardware minimum QLoRA 4-bit [22]; batas on-device
DRAM lihat [30]. Kualitas model hasil training bukan jaminan Tiko — lihat §5.

Sebelum menyerahkan dataset ke trainer, validasi dulu tanpa jaringan:
`tiko training validate --dataset ds.jsonl` (skema per format, field wajib,
chosen ≠ rejected, id duplikat, manifest schema/sha256/counts) — exit 1
saat tidak valid; test `TR-13`/`TR-14`.

#### Walkthrough memasang adapter sebagai provider chat (loop penuh)

```bash
# 1) dataset (consent + redaksi + kualitas + manifest)
tiko training consent grant chat
tiko training build --out ds.jsonl --format messages

# 2) training eksternal — contuh MLX LoRA → GGUF → llama-server
#    (mlx_lm.lora --train --data <dir-dengan-train.jsonl>)
#    (export GGUF adapter, lalu:) llama-server -m base.gguf --adapter adapter.gguf --port 8080

# 3) pasang sebagai provider di agent.yaml (tanpa API key):
#    providers:
#      chat:
#        local_adapter:
#          type: llamacpp
#          base_url: http://127.0.0.1:8080/v1
#          model: local-adapter
#    default_provider: chat

# 4) gerbang regresi — skor tidak boleh turun vs baseline pre-training
tiko eval suite --rag fixture.json --out baseline.json   # sebelum ganti provider
tiko eval suite --rag fixture.json --baseline baseline.json   # sesudah; exit 1 saat regresi
```

### 6.3 Data sensitif — DP/federated (T4)

Build dengan flag `--sensitive` menulis `"sensitive": true` di manifest —
artinya dataset mengandung data pribadi/rahasia yang tidak bisa dihapus
sepenuhnya oleh redaksi pola (redaksi berbasis regex tidak menangani PII bentuk
bebas). Kebijakan:

- Dataset `sensitive` **tidak** direkomendasikan ditraining tanpa proteksi:
  pakai DP-SGD [25] (MLX/axolotl punya opsi DP terbatas; opsi paling matang ada
  di framework riset Opacus/PyTorch) atau federated (FedAvg [26], datanya tidak
  pernah keluar perangkat).
- Alternatif tanpa DP: kurangi scope consent (jangan grant `memory`/`files`),
  perkecil `--file`/`--include-memory`, dan andalkan unlearning (§2.5) —
  dengan catatan jujur TOFU [27]: hapus dataset ≠ menghapus dari bobot adapter;
  retrain adapter dari data tersisa tetap wajib.
- Flag tercatat di manifest sehingga keputusan training teraudit.

## 7. Referensi

- Rencana & 33 referensi paper/jurnal: [docs/20](20-REFERENSI-AI-TRAINING-2026-11-30.md)
  §3 (pipeline), §5 (tabel referensi — nomor `[n]` di dokumen ini merujuk ke
  tabel tersebut).
- Benchmark internal: [docs/19](19-AUDIT-AWESOME-AGENTS-VERIF-2026-11-29.md) §5.
- Self-learning & eval harvest: [docs/06](06-AGENT-ALGORITMA-SELFLEARNING.md).
- Indeks fitur & kontrak dokumentasi: [docs/00-INDEX](00-INDEX.md).
