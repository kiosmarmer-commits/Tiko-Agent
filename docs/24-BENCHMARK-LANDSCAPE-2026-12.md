# 24 — Lanskap Benchmark & Pembanding Agent Eksternal (2026-12)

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
  (`--tau2`) memakai **user terskrip deterministik** (bukan simulator) —
  mengukur kepatuhan action multiset + jawaban akhir. Lebih murah dan
  deterministik untuk CI, tapi bukan pengganti benchmark resmi.
- **[LiveCodeBench](https://livecodebench.github.io)** & **[HAL](https://hal.io)**:
  tren evaluasi kontinu (soal baru setelah cutoff model) + holistik
  agent leaderboard. Belum ada harness Tiko untuk ini — backlog.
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
   (GAIA-style/tau2-style) mengukur regresi, bukan reputasi.
2. Katalog MCP belum tersurvei/kompatibel secara resmi dengan ekosistem
   registry publik.
3. Interoperabilitas: ACP (Agent Communication Protocol) sudah ada
   (server-side di `agent_tools/src/acp_agent.dart` + kapabilitas
   client-side `fs/*`, `session/request_permission`, `terminal/*`).
   Yang masih belum: dukungan AGENTS.md di runtime (file ini untuk
   kontributor, bukan fitur runtime) dan portabilitas skill lintas agent.
4. Harness LiveCodeBench-style kini ada di runtime: `tiko eval codebench`
   (`tiko_runtime/src/codebench.dart`) — 4 skenario LiveCodeBench
   (generation, self-repair, execution, test-prediction) dengan evaluasi
   berbasis eksekusi nyata dan gerbang kontaminasi `release_date >= cutoff`.
   Yang tetap belum: skor publik/independen (HAL/leaderboard) — butuh
   publikasi eksternal.

## 5. Sumber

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
