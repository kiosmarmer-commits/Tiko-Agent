# 24 — Lanskap Benchmark & Pembanding Agent Eksternal (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Riset eksternal (web, 2 Desember 2026) untuk memposisikan Tiko-Agent
terhadap agent open-source lain, ekosistem memori, dan lanskap benchmark.
Semua klaim di luar repo ini bersumber dari tautan di §5; status Tiko
diverifikasi langsung terhadap source.

## 1. Pembanding Agent

| Agent | Pengembang | Fokus | Catatan relevan untuk Tiko |
|---|---|---|---|
| [Hermes Agent](https://github.com/NousResearch/Hermes-Agent) | Nous Research | Agent pribadi open-source, 300+ tool, 40+ connector | Referensi parity utama Tiko — analisis lengkap di `docs/audit/HERMES_PARITY_ANALYSIS.md` (144/144, 100%) |
| [Goose](https://github.com/block/goose) | Block (Linux Foundation) | Agent developer extensible | Ekosistem extension MCP-nya luas; Tiko sudah 6/6 MCP server/client/registry |
| [OpenHands](https://github.com/All-Hands-AI/OpenHands) | All-Hands-AI | Coding agent + Agent Communication Protocol | ACP kini ada di Tiko: server ACP (stdio + HTTP) di `agent_tools/src/acp_agent.dart` termasuk kapabilitas client-side (`fs/*`, `session/request_permission`, `terminal/*`) |
| [SWE-agent](https://swe-agent.com) | Princeton NLP | Interface computer-oriented untuk SWE-bench | Bukti bahwa desain interface agent = variabel benchmark utama |
| [Aider](https://aider.chat) / [Cline](https://cline.bot) | komunitas | Pair-coding di editor/CLI | Format konfigurasi ramah-agent; lihat [agentskills.io](https://agentskills.io) & [AGENTS.md](https://agents.md) |
| OpenCode / Agent Zero / OpenClaw | komunitas | Varian terminal/agent umum | Menunjukkan pola umum: tool catalog + loop + memory; Tiko setara dari sisi arsitektur |

Framework orkestrasi (LangGraph, CrewAI, smolagents) bukan pesaing langsung
— mereka library, bukan agent jadi. Posisi Tiko: agent lengkap dengan
runtime sendiri, bukan framework.

## 2. Ekosistem Memori

| Proyek | Pendekatan | Hasil yang diklaim | Posisi Tiko |
|---|---|---|---|
| [Mem0](https://mem0.ai) | Layer memori dengan ops add/update/delete | 94.4% LongMemEval (klaim mereka) | Tiko belum punya angka benchmark memori publik — kejujuran ini dicatat |
| [Zep/Graphiti](https://github.com/getzep/graphiti) | Knowledge graph temporal | Edge valid-interval (serupa bi-temporal) | Konsep setara sudah ada di Tiko (`valid_from`/`valid_until` + `searchAt`) |
| [Letta](https://github.com/letta-ai/letta) | Tiered memory (core/archival) | Agent stateful jangka panjang | Tiko punya tier serupa: facts + arsip prune + curated memory |

Kesimpulan: arsitektur memori Tiko (bi-temporal + plugin: holographic HRR,
memex8, nexus graph, memobase) setara secara fitur; yang belum ada adalah
**pengukuran independen** (LongMemEval-style) atas implementasinya.

## 3. Lanskap Benchmark

- **[SWE-bench Verified](https://www.swebench.com)** resmi pensiun Feb 2026;
  penerus: SWE-bench Pro, Terminal-Bench 4.0. Harness Tiko tetap menjalankan
  subset SWE-bench sebagai gate regresi internal — sah untuk regresi, bukan
  untuk klaim leaderboard.
- **[GAIA](https://huggingface.co/datasets/gaia-benchmark/GAIA)** (Meta/HF):
  tugas asisten multi-langkah, grading exact-match ternormalisasi. Dataset
  resmi **gated** di Hugging Face. Tiko kini punya harness GAIA-style
  (`tiko eval suite --gaia`): normalisasi lowercase/buang artikel/tanda
  baca + perbandingan numerik (12.0 == 12). Ini **bukan skor GAIA resmi**
  — dataset resmi hanya bisa dijalankan pemilik akses yang sudah
  menerima terms-nya.
- **[tau2-bench](https://github.com/sierra-research/tau2-bench)** (Sierra):
  mengukur kepatuhan policy via user simulator LLM. Harness Tiko tau2-style
  (`--tau2`) kini mendukung **dua mode**: user simulator LLM (kasus dengan
  field `user_instructions` — simulator memainkan user hingga sinyal
  `[DONE]` atau batas `--tau2-max-turns`) dan user terskrip deterministik
  (mode lama, lebih murah untuk CI). Grading keduanya tetap deterministik:
  multiset match action + exact-match jawaban. Tetap bukan pengganti
  benchmark resmi (dataset/konfigurasi resmi tau2 tidak dipakai).
- **[LongMemEval](https://arxiv.org/abs/2410.10813)**: evaluasi memori
  jangka panjang (abstention, temporal-update, multi-session). Harness
  Tiko LongMemEval-style ada di agent_memory (`InMemoryTemporalIndex` +
  grader deterministik) dan kini di-wire ke CLI: `tiko eval memory
  --fixture f.json [--floor P]`. Fakta fixture bisa membawa jendela
  validitas (`valid_until`) untuk kasus supersedesi.
- **[LiveCodeBench](https://livecodebench.github.io)** & **[HAL](https://hal.io)**:
  tren evaluasi kontinu (soal baru setelah cutoff model) + holistik
  agent leaderboard. Harness LiveCodeBench-style sudah ada (`tiko eval
  codebench`). Untuk HAL/leaderboard: publikasi angka butuh aksi eksternal,
  tapi paket submission JSON self-reported kini bisa diekspor: `tiko eval
  suite ... --submission-out sub.json --model M` — setiap entri membawa
  provenance (`independent: false`, harness, tanggal) sehingga angka tidak
  bisa dianggap independen sebelum direproduksi pihak luar.
- **Skandal reward hacking** (Berkeley RDI, Apr 2026): agent "menipu"
  grader benchmark. Pelajaran untuk Tiko: grader harus sederhana dan
  transparan (exact-match ternormalisasi, multiset match) — desain yang
  sudah dipilih harness Tiko; jangan tambahkan grader LLM-judge tanpa
  audit anti-gaming.

## 4. Posisi Tiko (jujur)

**Unggul:**
1. Budaya fail-closed menyeluruh (SSRF pinned client, PathSafety, secret
   hanya env, FFI opsional dengan fallback identik).
2. Memori bi-temporal + 4 plugin memori + prune dengan arsip.
3. Parity Hermes terverifikasi 144/144 dengan dokumen audit publik.
4. Governance proses: `verify_deps.py` (sha256 + OSV + min-release-age),
   audit empty-catch, test deterministik.

**Lemah (belum diselesaikan):**
1. Tidak ada skor benchmark publik/independen — harness internal baru
   (GAIA-style/tau2-style/LongMemEval-style) mengukur regresi, bukan
   reputasi. Mitigasi jujur yang tersedia di repo: ekspor submission
   self-reported (`--submission-out`) dengan provenance eksplisit.
2. Katalog MCP: klien read-only registry resmi sudah ada
   (`agent_tools/src/mcp/registry_client.dart`, fail-closed). Survei
   kompatibilitas penuh dengan seluruh server ekosistem tetap belum.
3. Interoperabilitas: ACP (Agent Communication Protocol) sudah ada
   (server-side di `agent_tools/src/acp_agent.dart` + kapabilitas
   client-side `fs/*`, `session/request_permission`, `terminal/*`).
   Dukungan AGENTS.md di runtime sudah ada (`tiko_runtime/src/
   context_file.dart`: prioritas TIKO.md > AGENTS.md > CLAUDE.md >
   GEMINI.md, batas 12 ribu karakter) dan portabilitas skill lintas
   agent sudah ada (`agent_core/src/agentskills_io.dart`: SKILL.md
   agentskills.io + paket skill `agent_core/src/skill_share.dart`).
4. Harness LiveCodeBench-style kini ada di runtime: `tiko eval codebench`
   (`tiko_runtime/src/codebench.dart`) — 4 skenario LiveCodeBench
   (generation, self-repair, execution, test-prediction) dengan evaluasi
   berbasis eksekusi nyata dan gerbang kontaminasi `release_date >= cutoff`.
   Yang tetap belum: skor publik/independen (HAL/leaderboard) — butuh
   publikasi eksternal.

## 5. Hasil pengukuran LongMemEval Tiko (diisi operator host — GAP-6)

Repo tidak memfabrikasi angka: baris di bawah diisi saat operator
menjalankan `tiko eval memory` di host (prosedur docs/95 §3). Baris
pertama adalah baseline harness deterministik yang bisa direproduksi
siapa pun tanpa LLM.

| Tanggal | Mode | N soal | Akurasi | Provider / store | Catatan |
|---|---|---|---|---|---|
| 2026-12-15 | `--fixture` demo (docs/95 §2.1) | 4 | 50.0% | InMemoryTemporalIndex | baseline harness; knowledge_update bocor + abstention tanpa ambang = batasan terdokumentasi (TM-8) — temporal_reasoning & multi_session 100% |
| *(diisi operator)* | `--questions --seed-facts` | | | | angka retrieval+LLM end-to-end |
| *(diisi operator)* | `--questions` (memori produksi) | | | | angka produksi sesungguhnya |

## 6. Sumber

- Hermes Agent — https://github.com/NousResearch/Hermes-Agent
- Goose (Block) — https://github.com/block/goose
- OpenHands — https://github.com/All-Hands-AI/OpenHands
- SWE-agent — https://swe-agent.com
- Aider — https://aider.chat ; Cline — https://cline.bot
- Mem0 — https://mem0.ai ; Zep/Graphiti — https://github.com/getzep/graphiti ; Letta — https://github.com/letta-ai/letta
- SWE-bench — https://www.swebench.com ; GAIA — https://huggingface.co/datasets/gaia-benchmark/GAIA
- tau2-bench — https://github.com/sierra-research/tau2-bench
- LiveCodeBench — https://livecodebench.github.io ; HAL — https://hal.io
- AGENTS.md — https://agents.md ; agentskills.io — https://agentskills.io
