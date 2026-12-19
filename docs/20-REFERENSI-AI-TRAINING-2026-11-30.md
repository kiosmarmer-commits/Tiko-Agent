# 20 — Referensi AI Training: Dataset dari Data Agent & Data User (dengan Consent)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-11-30 · Status: **Referensi + implementasi mayoritas** — item
1–8 §6 terimplementasi (fase T0–T5, lihat [docs/21](21-ROADMAP-AI-TRAINING-2026-11-30.md));
sisa opsional: otomatisasi retrain trainer eksternal (T2 lanjutan)

## 1. Latar & pertanyaan

Pertanyaan: *dapatkah kita membuat dataset training untuk AI berdasarkan data yang
dipelajari agent selama ini (trayektori, memory, skill) dan data yang user
tambahkan — hanya bila user mengizinkan — untuk training AI lokal milik user
sendiri?*

Jawaban singkat: **ya, dan ini pola yang mapan di literatur** — disebut
*agent trajectory fine-tuning* / *experiential learning* (§4). Prasyaratnya tiga:
consent eksplisit per-sumber data, redaksi PII/secret sebelum data keluar dari
perangkat, dan filter kualitas dataset (data buruk menurunkan model — bukti di
[15], [16]). Tidak ada satu pun tahap yang mensyaratkan API key: seluruh
pipeline dataset dapat berjalan lokal; hanya training model itu sendiri yang
memerlukan compute lokal (GPU/Apple Silicon) melalui trainer eksternal.

## 2. Aset Tiko yang sudah ada (baseline jujur)

| Aset | Lokasi | Peran dalam pipeline training |
|---|---|---|
| `TrajectoryLogger` — JSONL append-only `data/trajectories` (session/input/output/tools/latency/success) | `agent_core/src/trajectory.dart` | Bahan mentah dataset (tahap 1) |
| `batch export --out out.jsonl [--sharegpt] [--no-redact]` — redaksi secret default-on | `apps/tiko/bin/tiko.dart` (P5) | Tahap 2 (redaksi) sudah ada |
| `eval harvest --dir ... --out golden.jsonl` — panen golden dari trayektori sukses (dedupe) | `benchmark_replay.dart` (S19-D) | Tahap 3 (filter kualitas berbasis sukses) |
| Self-evolution B4: trajectory ledger + blended reward | `self_evolution.dart` | Sinyal reward untuk ranking data (RAFT-style) |
| Feedback loop P1-8: tawarkan trayektori tiap turn | `tiko_runtime.dart` | Sumber preferensi user (DPO-style pasangan sukses/gagal) |
| Plugin consent ledger `plugins/consents.json` | `agent_core/src/plugin_consent.dart` | Pola consent yang bisa diperluas ke data training |
| `BenchmarkSuite` (docs/19 §5) + golden eval | `benchmark_suite.dart` | Gerbang regresi pasca-training (tahap 6) |

## 3. Pipeline yang direkomendasikan (tahap 0–6)

0. **Consent ledger data-training** — opsi `training_consent:` default **off**
   fail-closed; user memberi/menarik izin per sumber (chat, memory, file).
   Pola: [27], [28] — consent itu menusuri dan menurun, jadi ledger harus
   versi-kan dan bisa ditarik.
1. **Koleksi trayektori** — `TrajectoryLogger` sudah cukup; tambahkan field
   `consent_scope` + hash redaksi pada entri baru.
2. **Redaksi** — default `redactSecrets` (sudah ada). Paparan PII hilang setelah
   redaksi; salinan mentah tidak pernah masuk dataset (prinsip data
   minimization).
3. **Kurasi & filter kualitas** — ambil hanya trayektori sukses
   (`eval harvest`), dedupe, lalu skor kualitas: AgentRater-style [2],
   complexity/dedup Deita [15], atau filter threshold AlpaGasus [16].
   FireAct membuktikan **500 trayektori berkualitas sudah cukup** untuk gain
   besar [4] — kurasi > kuantitas (LIMA [14]).
4. **Format dataset** — konversi ke format messages standar
   (chat/system-user-assistant-tool), gaya AgentInstruct [1] / AgentOhana [2]:
   satu objek per step multi-turn; opsi `--sharegpt` sudah ada di export.
   Negatif sample (trayektori gagal berlabel) menurunkan halusinasi [3].
5. **Training lokal** — Tiko **tidak mengimplementasikan trainer sendiri**;
   ekspor dataset lalu panggil trainer eksternal (MLX, llama.cpp finetune,
   Unsloth/axolotl) dengan LoRA/QLoRA [21], [22] agar feasible di
   consumer hardware; on-device limit DRAM → [30].
6. **Gerbang regresi** — setelah adapter hasil fine-tune dipasang kembali
   sebagai provider, jalankan `tiko eval suite` + golden: skor tidak boleh
   turun (gate pasca-training). Preferensi user sukses/gagal menjadi pasangan
   DPO [23] di iterasi berikutnya (ReST [11] / RAFT [12] loop).
7. **Unlearning saat consent ditarik** — hapus entri dataset; jika adapter
   sudah dilatih, retrain LoRA tanpa subset (feasible karena dataset lokal
   kecil) — unlearning from-scratch adalah satu-satunya yang terbukti
   memadai pada benchmark TOFU [27].

## 4. Kategori referensi

- **A. Training agent dari trayektorinya sendiri**: [1]–[9]
- **B. Bootstrap & self-improvement data**: [10]–[13], [24]
- **C. Kurasi & seleksi data**: [14]–[17]
- **D. Metode training efisien lokal**: [18]–[23]
- **E. Consent, privasi, unlearning**: [25]–[28]
- **F. Format trayektori & baseline agent**: [29]–[32]

## 5. Tabel referensi (33; ≥20 dicari & diverifikasi via web)

| # | Referensi | Venue | Relevansi Tiko |
|---|---|---|---|
| 1 | [AgentTuning](https://arxiv.org/abs/2310.12823) (Zeng et al. 2023) | arXiv | AgentInstruct: instruksi-tuning dari trayektori interaksi berkualitas — blueprint dataset Tiko |
| 2 | [AgentOhana](https://arxiv.org/abs/2402.15506) (Zhang et al. 2024) | ICLR 2024 | Unifikasi format trayektori multi-turn + AgentRater (filter kualitas 0–5) — desain tahap 3–4 |
| 3 | [Agent-FLAN](https://aclanthology.org/2024.findings-acl.557/) (Chen et al. 2024) | ACL 2024 Findings | Dekomposisi kapabilitas + negative samples menurunkan halusinasi |
| 4 | [FireAct](https://arxiv.org/abs/2310.05915) (Chen et al. 2023) | arXiv | 500 trayektori GPT-4 → +77% HotpotQA di Llama2-7B; keberagaman task/method penting |
| 5 | [AgentGym / AgentEvol](https://arxiv.org/abs/2406.04151) (Xi et al. 2024) | ACL 2025 | AgentTraj + self-evolution lintas environment — paralel self-evolution B4 |
| 6 | [ExpeL](https://arxiv.org/abs/2308.10144) (Zhao et al. 2024) | AAAI 2024 | Belajar dari pengalaman tanpa update parameter (insight + recall) — jalur tanpa-GPU |
| 7 | [Agent Workflow Memory](https://arxiv.org/abs/2409.07429) (Wang et al. 2024) | arXiv | Induksi workflow reusable dari trayektori sukses — bahan SOP/skill |
| 8 | [Voyager](https://arxiv.org/abs/2305.16291) (Wang et al. 2023) | TMLR 2023 | Skill library dari pengalaman — paralel skill curriculum Tiko |
| 9 | [Reflexion](https://arxiv.org/abs/2303.11366) (Shinn et al. 2023) | NeurIPS 2023 | Refleksi verbal atas kegagalan — sumber data preferensi negatif |
| 10 | [STaR](https://arxiv.org/abs/2203.14465) (Zelikman et al. 2022) | NeurIPS 2022 | Bootstrap: rationeal sukses jadi data training iteratif |
| 11 | [ReST](https://arxiv.org/abs/2308.08998) (Gulcehre et al. 2023) | DeepMind | Loop sample→filter→fine-tune offline (growing batch RL) — pola iterasi Tiko |
| 12 | [RAFT](https://arxiv.org/abs/2304.06767) (Dong et al. 2023) | TMLR 2023 | Ranking by reward lalu SFT — pakai blended reward self-evolution sebagai ranker |
| 13 | [Self-Instruct](https://aclanthology.org/2023.acl-long.754/) (Wang et al. 2023) | ACL 2023 | Bootstrap instruksi + input + output dari model, filter dedupe — augmentasi dataset |
| 14 | [LIMA](https://arxiv.org/abs/2305.11206) (Zhou et al. 2023) | NeurIPS 2023 | 1.000 contoh terkurasi cukup untuk alignment — kurasi > kuantitas |
| 15 | [Deita](https://arxiv.org/abs/2312.15685) (Liu et al. 2024) | ICLR 2024 | Skor complexity+quality+diversity untuk seleksi otomatis 6K sample |
| 16 | [AlpaGasus](https://arxiv.org/abs/2307.08701) (Chen et al. 2024) | ICLR 2024 | Filter 52K→9K sample → model lebih baik & training 5.7x lebih cepat |
| 17 | [WizardLM / Evol-Instruct](https://arxiv.org/abs/2304.12244) (Xu et al. 2024) | ICLR 2024 | Evolusi kedalaman instruksi — augmentasi dari query user nyata |
| 18 | [Distilling step-by-step](https://aclanthology.org/2023.findings-acl.507/) (Hsieh et al. 2023) | ACL 2023 Findings | Distilasi reasoning ke model kecil dengan data jauh lebih sedikit |
| 19 | [InstructGPT / RLHF](https://arxiv.org/abs/2203.02155) (Ouyang et al. 2022) | NeurIPS 2022 | Baseline SFT → preference → RL; sumber demografi consent |
| 20 | [FLAN](https://arxiv.org/abs/2109.01652) (Wei et al. 2022) | ICLR 2022 | Instruksi multi-task meningkatkan zero-shot — argumen hybrid data [1] |
| 21 | [LoRA](https://arxiv.org/abs/2106.09685) (Hu et al. 2022) | ICLR 2022 | Parameter-efficient tuning — prasyarat training lokal feasible |
| 22 | [QLoRA](https://arxiv.org/abs/2305.14314) (Dettmers et al. 2023) | NeurIPS 2023 | 4-bit NF4 + LoRA → fine-tune 65B di satu GPU consumer |
| 23 | [DPO](https://arxiv.org/abs/2305.18290) (Rafailov et al. 2023) | NeurIPS 2023 | Preferensi tanpa reward model — pasangan sukses/gagal trayektori Tiko |
| 24 | [Self-Rewarding LMs](https://arxiv.org/abs/2401.10020) (Yuan et al. 2024) | arXiv | Model memberi reward ke outputnya sendiri (LLM-as-judge) — skoring dataset otomatis |
| 25 | [DP-SGD](https://arxiv.org/abs/1607.00133) (Abadi et al. 2016) | ACM CCS 2016 | Diferensial privasi saat training data sensitif (opsional, jurnal) |
| 26 | [FedAvg / Federated Learning](https://arxiv.org/abs/1602.05629) (McMahan et al. 2017) | AISTATS 2017 | Training terdistribusi tanpa data keluar perangkat (jurnal) |
| 27 | [TOFU](https://arxiv.org/abs/2401.06121) (Maini et al. 2024) | COLM 2024 | Unlearning LLM: benchmark + bukti metode post-hoc tidak memadai → retrain kecil |
| 28 | [Consent in Crisis](https://arxiv.org/abs/2407.14933) (Longpre et al. 2024) | arXiv | Audit consent: preferensi penggunaan data berubah cepat → consent harus bisa ditarik |
| 29 | [ReAct](https://arxiv.org/abs/2210.03629) (Yao et al. 2023) | ICLR 2023 | Format Thought/Action/Observation — format normalisasi trayektori |
| 30 | [LLM in a flash](https://arxiv.org/abs/2312.11514) (Alizadeh et al. 2023) | ECCV 2024 | Inference on-device dengan DRAM terbatas — batas realistis training lokal |
| 31 | [Toolformer](https://arxiv.org/abs/2302.04761) (Schick et al. 2023) | NeurIPS 2023 | Data pemanggilan API yang disaring — preseden data tool-use |
| 32 | [MemGPT / Letta](https://arxiv.org/abs/2310.08560) (Packer et al. 2023) | arXiv | Memory hierarkis sebagai sumber data jangka panjang |
| 33 | [Instruction tuning survey](https://arxiv.org/abs/2308.10792) (Zhang et al. 2023) | arXiv | Survey format & desain dataset instruksi (meta) |

Catatan verifikasi: nomor 1–16, 28, 30 diverifikasi langsung via pencarian web
pada 2026-11-30; sisanya paper kanonik dengan ID arXiv stabil.

## 6. Kesenjangan implementasi

Status per item (pedoman & roadmap fase T0–T5:
[docs/21](21-ROADMAP-AI-TRAINING-2026-11-30.md)):

1. **Consent ledger untuk data training** (bukan hanya plugin) — ✅
   terimplementasi (T0): `TrainingConsentLedger` (`tiko_runtime`, store
   `<dataDir>/training_consent.json`), config `training_data:` default off,
   per-scope (`chat`/`memory`/`files`), bisa ditarik + audit log, fail-closed;
   CLI `tiko training consent grant|revoke|status`; test `TR-1`, `TR-6`.
2. **Dataset builder** — ✅ terimplementasi (T0+T1): `TrainingDatasetBuilder`
   (`tiko_runtime`) — `data/trajectories` → format `messages` (default) /
   `sharegpt` / `dpo` / `text` dengan redaksi `redactSecretText` (shared
   dengan `exportForTraining`), dedupe sha256, manifest
   `<out>.manifest.json` skema v1 (counts per tahap + sha256 +
   previous_sha256); sumber tambahan ber-consent: fakta memori
   (`--include-memory`, consent `memory`) dan file user (`--file`, consent
   `files`) sebagai baris teks continued-pretraining; CLI
   `tiko training build`; test `TR-2`, `TR-3`, `TR-8`, `TR-9`.
3. **Skor kualitas otomatis** — ✅ terimplementasi (T0, deterministik):
   `trainingQualityScore` 0–100 (sukses +40, panjang bermakna +20, output
   utuh +15, tool +10, latency normal +15); dedupe + ambang `min_quality`.
4. **LLM-judge khusus panen** — ✅ terimplementasi (T1, default off):
   `TrainingDatasetBuilder.judgePair` (callback provider LLM) memberi skor
   0–100 pada pasangan DPO hasil panen ([24] Self-Rewarding LMs,
   LLM-as-judge); off default + fail-open (error judge → pasangan tetap
   ditulis tanpa skor), cap `maxJudgePairs` = 200 per build; CLI
   `tiko training build --judge`; manifest `judge_enabled`; test
   `TR-11`, `TR-12`.
4. **Pasangan preferensi DPO** — ✅ terimplementasi (T0+T1): pasangan dari
   trayektori (input identik, sukses vs gagal, test `TR-4`) **dan** panen
   dari feedback 👍/👎 user via ledger self-evolution (LEARN-01/C1,
   `_buildFeedbackPairs`, test `TR-7`); dedupe lintas sumber, ranking
   membaurkan skor LLM-judge B4 bila diaktifkan.
5. **Validator dataset** — ✅ terimplementasi (T1): `TrainingDatasetValidator`
   (`tiko_runtime`) memeriksa JSONL sebelum dipakai trainer eksternal:
   validasi per-format (`messages`/`sharegpt`/`dpo`/`text`), deteksi duplikat,
   garis korup, dan konsistensi manifest (skema `tiko-training-manifest/1`,
   sha256, counts); laporan `{ok, invalid_lines, duplicates, errors,
   warnings, stats, manifest}`; CLI `tiko training validate --dataset`; test
   `TR-13`, `TR-14` — menutup gap kualitas data [2] (AgentRater) tanpa
   dependensi eksternal.
6. **Unlearning** — 🟡 Partial (T0+T2 docs): revoke consent + hapus dataset
   turunan + jejak `previous_sha256` di `training_unlearn.log` (test
   `TR-5`); skema manifest v1 + panduan retrain trainer eksternal
   terdokumentasi di [docs/21](21-ROADMAP-AI-TRAINING-2026-11-30.md) §6;
   otomatisasi retrain adapter tetap di trainer eksternal (T2 lanjutan);
   GUI: kartu unlearn di halaman Training dengan dialog konfirmasi +
   endpoint `POST /v1/training/unlearn`.
7. **Workflow induction** — ✅ terimplementasi (T5): `WorkflowInducer`
   (`tiko_runtime`, `training_workflow.dart`) menambang n-gram urutan tool
   (n=2..5) dari trayektori sukses multi-tool, filter occurrences, ranking,
   subsumsi, lalu menghasilkan **kandidat** JSONL + opsional draft
   `SKILL.md` (`status: draft`) — review user + `tiko skills approve` wajib,
   tidak pernah auto-registered; data minimization (hanya nama tool, tanpa
   argumen/input/output); CLI `tiko training induce-workflows`; test
   `TW-1`…`TW-4`; rincian [docs/21](21-ROADMAP-AI-TRAINING-2026-11-30.md)
   §2.9.
8. **Antarmuka daemon & GUI** — ✅ terimplementasi: endpoint HTTP
   `/v1/training*` (GET status, POST consent/build/induce/unlearn) di
   `agent_gateway` — fail-closed 501 tanpa callback wiring, 400 untuk
   payload invalid, semua operasi tetap butuh `training_data.enabled=true`
   + consent scope eksplisit; halaman GUI Flutter "AI training" (route
   `training`, mode Advanced): consent chips per-scope, form build/induce/
   unlearn, review kandidat workflow, i18n en/id; test `TRAIN-API-1..3` +
   widget test `training_view_test.dart`; rincian
   [docs/21](21-ROADMAP-AI-TRAINING-2026-11-30.md) §2.10.
9. **Dokumentasi batasan** — ✅: Tiko membangun dataset & gerbang eval;
   eksekusi training tetap di trainer eksternal milik user (tidak menambah
   dependensi berat Python/GPU ke proyek Dart) — ditegaskan di
   [docs/21](21-ROADMAP-AI-TRAINING-2026-11-30.md) §1 dan §5.

Pipeline di atas **Implemented (opt-in), default off**, dengan wiring CLI,
daemon `/v1/training*`, dan GUI Training; status dan batasan diverifikasi melalui
test kontrak serta peta docs/00-INDEX. Governance dan runbook terkait dicatat di
[docs/126](126-AI-GOVERNANCE-2026-12-19.md).

## 7. Referensi terkait internal

- Benchmark internal: [docs/19](19-AUDIT-AWESOME-AGENTS-VERIF-2026-11-29.md) §5.
- Self-learning & eval harvest: [docs/06](06-AGENT-ALGORITMA-SELFLEARNING.md).
- Audit paper sebelumnya: [docs/18](18-AUDIT-PAPER-2026-11-28.md).
