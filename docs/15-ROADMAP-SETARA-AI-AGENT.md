# 15 — Roadmap Setara & Unggul vs AI Agent Lain

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


> **Catatan status:** dokumen ini adalah roadmap implementasi untuk menaikkan kapabilitas Tiko-Agent ke level setara (lalu unggul) dibanding agen AI mainstream, berdasarkan analisa gap (lihat `HERMES-TOOLS-GAP-ANALYSIS-2026-11-20.md` dan `docs/12`). Source dan test adalah kontrak implementasi. Lanjutan seri berikutnya — algoritma self-model fase 51+ — ada di [docs/33](33-ROADMAP-SELF-MODEL-ALGORITMA-2026-12.md).

**Terakhir diperbarui:** November 2026.

## 0. Prinsip

1. **Additive saja** — tidak ada fitur/fungsi yang dihapus; perilaku fail-closed default tetap default.
2. Setiap fase = 1 PR per fase (pola `vibe/<slug>-ed0e3f`) dengan test dan inventaris uji mengikuti konvensi repo.
3. Tanpa dependensi baru kecuali dijustifikasi; agen tetap untrusted dan semua aksi mediasi host.
4. Prioritas ditentukan pengungkit: kemampuan yang membuka fungsi lain didahulukan.

## 1. Status fase

| Fase | Judul | Status | Ringkasan |
|---|---|---|---|
| F1 — Daya eksekusi nyata | Host-exec opt-in + smoke setup | ✅ selesai | `sandbox.allow_host_exec` + `tiko setup --smoke` + panduan sandbox install.sh — lihat §2 |
| F2 — Coding agent | Repo map, git toolset, edit-loop | ✅ selesai | `code_context` + git toolset aman + edit-loop guard + wiring IdeIntegration — lihat §3 |
| F3 — Debugging superior | Error recall, log probe, post-mortem | ✅ selesai | `agent.error_recall` auto-recall 3 kecocokan/turn + tool `error_lookup`/`error_record` + `log_probe` (list/tail/grep/runs) + `VerifyPostMortem` lesson procedural — lihat §4 |
| F4 — Riset unggul | Multi-putaran refine + verify claims | ✅ selesai | refine terarah maks 2 putaran budget-guarded + verifikasi klaim evidence + dedupe sumber + ekspor PDF pure-Dart — lihat §5 |
| F5 — Otonomi & scheduling | context_from, digest, watcher | ✅ selesai | watcher probe + digest harian + chaining konteks (PR #164) — lihat §6 |
| F6 — Tuntas integrasi | smart-home wiring, voice/memory adapters | 🟡 implemented dengan batas | smart-home REST + approval + real-time/automasi (docs/131) + STT chain lengkap 10 provider (F6.2); QA provider/perangkat host-only — lihat §7 |
| F7 — Keunggulan kompondensal | Eval harness, cost observability | ✅ selesai | eval gate offline-first di CI + ledger cost per user/channel/day (PR #166) — lihat §8 |
| F8 — Otonomi aman bertingkat | Profil security + approval-remember | ✅ selesai | `security.profile` (strict/standard/trusted_workspace) + mode `guided` + `risk_overrides` + approval-remember session/workspace — lihat §9 |
| F9 — Rekomendasi benchmark agent | Retrieval, streaming compat, verifier, self-improvement | ✅ selesai | `code_search` BM25-lite hybrid + compat SSE token-level + usage token nyata + `verify_project auto` language-aware + `tiko eval harvest` — lihat §10 |
| F10 — Penutup gap defer eksplisit (S20) | computer_use, SWE-bench replay, VS Code ext, usage split | ✅ selesai | `agent.computer_use` (xdotool/scrot argv-array, default off) + `tiko eval swebench` + `editors/vscode-tiko/` + token usage end-to-end — lihat §11 |
| F11 — Otonomi mandiri V1 | Self-update + service systemd | ✅ selesai | `tiko update` (precheck fail-closed → ESTOP → ff-only → build-semua-dulu → install atomik → smoke → restart daemon) + `deploy/tiko-agentd.service` (Restart=on-failure, fail-closed tanpa crash-loop) — lihat §12 |
| F12 — Otonomi tujuan V3 | Papan misi (mission board) | ✅ selesai | `runMissionScan`: sinyal deterministik (job failure streak, kanban failed, error berulang) → turn analisis LLM tanpa tool → fallback deterministik → kartu `Misi:` ke backlog Kanban (dedupe); tool `mission_board` + `tiko mission scan\|list` — lihat §13 |
| F13 — Self-dev loop V4 | Branch → gate → push → PR → CI | ✅ selesai | tool `self_dev` (risk high): status/branch/commit via git argv tanpa shell; push **fail-closed** wajib lulus gerbang regresi eval replay (`allow_ungated` eksplisit untuk bypass); PR draft + baca CI via GitHub REST (token env `GITHUB_TOKEN`/`GH_TOKEN`, tanpa token ditolak) — lihat §14 |
| F14 — Ekonomi otonomi V5 | Auto-downgrade ke model lokal | ✅ selesai | `CreditEconomyRouter` (part file `credit_economy.dart`): saat `spentToday >= ratio × agent.daily_credit_limit_usd`, routing dipreferensikan ke provider lokal (config `agent.economy.local_provider` atau auto-detect tipe `ollama`/`ollama_native`/`llamacpp`); fail-open ke provider sehat lain, preferensi eksplisit + slash command tidak didowngrade, event `economy.downgrade` sekali per aktivasi — lihat §15 |
| F15 — Otonomi bot & jadwal | Job↔bot binding, pause/resume + budget bot, swarm persist, bot_discuss | ✅ selesai | `Job.bot` + validasi, `BotProfile.paused` + `dailyCreditLimitUsd`, `SwarmControl(persistPath:)` snapshot atomik lintas proses, tool `bot_discuss` (maks 5 bot × 3 ronde), REST `GET /v1/swarm/snapshot` — lihat §16 |
| F16 — Jadwal orkestra swarm | Job↔team binding (planner → DAG → sintesis) | ✅ selesai | `Job.team` eksklusif dengan `bot`; jadwal memicu `runBotTeam`; tool `schedule_job`/`update_job` schema `team`/`clear_team`; REST `team`/`clear_team` — lihat §17 |
| F17 — Mission executor | Klaim atomik kartu misi → turn bounded → done/failed | ✅ selesai | `runMissionExecute` (claim claimer `mission-executor`, maks 12 iterasi/40 tool-call/30k token/900s), tool `mission_board` aksi `execute`, REST `POST /v1/mission/execute` — lihat §18 |
| F18 — Mission autopilot | Loop otonom periodik scan→eksekusi | ✅ selesai | `MissionAutopilotEngine` (Timer periodic clamp 60..86400s, single-flight, ESTOP-aware), config `mission_autopilot:` (default off), snapshot di plugin agentd — lihat §19 |
| F19 — Mission governance | Kebijakan retensi sinyal + kontrol autopilot | ✅ selesai | `MissionRetentionStore` (anti-churn cap/cooldown, persist atomik), config `mission_retention:`, `pause()/resume()` engine, REST `GET /v1/mission/autopilot` + pause/resume, tool aksi `autopilot` — lihat §20 |
| F20 — Mission escalation | Eskalasi quarantine + self-healing + reset | ✅ selesai | event `mission.quarantined` sekali per sumber, tool/REST retention list+reset, GC entri basi > 14 hari — lihat §21 |
| F21 — Mission board GUI & CLI | Papan misi + autopilot + retention di Flutter/CLI | ✅ selesai | REST `POST /v1/mission/scan`; halaman Flutter `Mission board` (kartu + Kerjakan, panel autopilot Jeda/Lanjut, retensi + reset); CLI `tiko mission execute|autopilot|retention`; tabel status fase §1 dilengkapi F15–F20 — lihat §22 |
| F22 — Native FFI opsional | Akselerasi native fail-closed (Argon2id, BLAS dot, llama.cpp) | ✅ selesai | `NativeArgon2` (libargon2 → SecretStore unlock cepat), `NativeBlas` (cblas_ddot → BruteForceVectorIndex), `LlamaCppProvider` (inferensi lokal via FFI, config `providers.chat.*.type: llama_cpp` + `model_path`) — semuanya optional + fallback pure Dart — lihat §23 |
| F23 — Kompaksi delta ACE | Playbook bullet delta anti context-collapse | ✅ selesai | `DeltaCompactor` (agent_core): ringkasan persist sebagai playbook append-only — bullet lama tak pernah direwrite, hanya pesan unseen (hash sha256) didistilasi jadi delta bullet (LLM auxiliar bila ada, fallback heuristik), merge deterministik (dedupe/evict FIFO cap); wiring `/compact` + idle compaction via config `agent.delta_compaction` (default off) — lihat §24 |
| F24 — LlamaCppProvider v2 | Worker isolate persisten (model load sekali) + prompt format opsional | ✅ selesai | `LlamaCppProvider` v2: model dimuat sekali per provider di worker isolate berumur panjang (v1: spawn + load model per turn — dominan pada loop agent), protokol JSON-map serial ber-id, respawn-on-crash, `close()` idempoten; `prompt_format: plain\|chatml` (default plain = format v1 byte-identik); fail-closed & opaque-params dipertahankan — lihat §25 |
| F25 — Memori bi-temporal | Event-time valid_from/valid_until ala Zep/Graphiti + harness LongMemEval-style | ✅ selesai | `Fact.validFrom/validUntil` + `isActiveAt` (agent_core); migrasi v7 + `searchAt` point-in-time + `invalidateFact` (supersede tanpa hapus) di `SqliteMemoryStore` & `PersistentMemoryStore`; harness `LongMemEval` deterministik (temporal_reasoning/knowledge_update/abstention/multi_session + `InMemoryTemporalIndex` referensi) di rag_benchmark — lihat §26 |
| F26 — Arsip varian DGM | Evolusi non-greedy ala Darwin Gödel Machine | ✅ selesai | `DgmVariantArchive` + `DgmVariant` (tiko_runtime): snapshot append-only metrik empiris per skill ('initial'/'improved'/'regressed' saat konsolidasi, 'quarantined' saat demosi), persist atomik, korup → kosong (fail-closed), cap FIFO 256; `parentCandidate()` seleksi induk anti-regresi (hanya varian dengan bukti data lebih baik), `bestArchived` gerbang minSamples — lihat §27 |
| F27 — Pemulihan non-greedy aktif | Rollback skill ke varian arsip saat regresi (menutup lingkaran DGM) | ✅ selesai | `_recoverRegressed()` di `SelfEvolutionEngine`: bila varian arsip mengungguli varian aktif (mean + `rollbackMinImprovement` 0.05, sampel ≥ `archiveMinSamples`, body tersimpan, sha256 ≠ aktif), konten skill dipulihkan ke varian arsip (status `trial`, cap `maxRollbacksPerDay` 2, event `evolution.rolled_back`, snapshot `rolled_back` dengan lineage `parentId` + body lama terjaga); skill runtuh dengan kandidat layak dipulihkan alih-alih didemosi; tanpa bukti → jalur quarantine lama — lihat §28 |
| F28 — Kurikulum otomatis frontier | Agent mengusulkan sendiri tugas latihan di frontier kemampuan (Voyager) | ✅ selesai | `FrontierCurriculum` + `FrontierTask` (tiko_runtime, arXiv 2305.16291): tugas latihan baru dibangkitkan deterministik (tanpa LLM) dari bukti bandit — `recover` (mean < 0.2, latihan dasar), `drill` (band 0.2..0.8, difficulty 1..3 naik seiring mean), `extension` (mean ≥ 0.8, komposisi dengan skill kuat lain, pasangan mean tertinggi tie-break slug); fail-closed (sampel < minSamples → tanpa usulan), dedup open task per skill + cap global open/FIFO total, persist atomik korup → kosong, `next()` prioritas recover→drill→extension difficulty asc, `recordOutcome` + event; `proposeFrom(engine)` wiring bandit — lihat §29 |
| F29 — Memori graf entitas | Retrieval multi-hop ala HippoRAG di atas fakta teks | ✅ selesai | `EntityGraphMemory` (agent_memory, arXiv 2405.14831): ekstraksi entitas deterministik tanpa LLM (rangkaian token kapital + nama berkutip, minus stopword), relasi ko-okurensi berbobot (bobot = jumlah fakta bersama), retrieval **Personalized PageRank** dari seed query → fakta diranking massa PPR entitasnya dengan jarak hop BFS — pertanyaan tanpa kata bersama tetap terjawab via entitas perantara (Alice → Acme → Paris); fail-closed (query tanpa entitas → kosong), fakta inaktif/bi-temporal disaring pemanggil, persist atomik korup → kosong, cap entitas deterministik, `removeFact`; test HG-1..HG-9 — lihat §30 |
| F30 — Meta Agent Search | Agent menemukan varian agent sendiri, diuji vs baseline | ✅ selesai | `MetaAgentSearch` + `AgentProgram` + `AgentProgramArchive` (tiko_runtime, arXiv 2408.08435): program agent = spesifikasi deklaratif aman (system prompt, tool filter, parameter loop) — bukan kode arbitrer; loop generasi: seed baseline → mutasi deterministik (5 strategi berputar: narrow/widen tools, raise iterations, lower tokens, prompt guard — strategi tak relevan dilewati) → evaluasi empiris via runner host dengan aturan penilaian identik eval gate F7 → arsip ala DGM (id monotonik, FIFO 128, atomik, korup → kosong); `champion()` fail-closed (sampel ≥ minSamples, meanPassRate > baseline + minImprovement, tie-break token lebih hemat) — test MS-1..MS-10 — lihat §31 |

## 2. Fase F1 — Daya eksekusi nyata

Masalah: `ShellTool` ditolak fail-closed bila tidak ada sandbox OS (`SandboxKind.none` → `UnsupportedError`) dan default provider mock — di host polos, kemampuan eksekusi agen nyaris nol.

1. **`sandbox.allow_host_exec` (default `false`)** — ✅: bila tidak ada sandbox OS tersedia, tool `shell` menjalankan argv array **TANPA interpreter shell** (pola `verify_project` di `verify_tool.dart`): validasi metachar + `PathSafety` (symlink-aware) + jail workspace tetap berjalan, timeout 15s, output cap 50.000 char. Konvensi mengikuti `CodeExecutionConfig.allowUnsafeLocalExecution` (`docs/07` §5).
   - Config: `tiko_config.dart` (`sandboxAllowHostExec`), wiring `tiko_runtime.dart` → `createBuiltinTools(allowHostExec: ...)`, implementasi `builtin.dart` (`ShellTool.allowHostExec`).
   - Uji: `shell_host_exec_test.dart` (flag off → ditolak; flag on → output/exit nyata; jail & metachar tetap), `tiko_config_test.dart` (parse default/true/non-bool).
2. **Smoke-test provider pasca-setup** — ✅: `tiko setup --smoke` menjalankan satu turn agentic uji (“hitung 5+1” → tool `calc` → jawaban “6”) lewat `TikoRuntime.create` + `chatWithStatus`; turn 1 tool call ≈70 ms dengan mock; gagal → exit code 1 dengan pesan; health/circuit-breaker probe tetap tersedia via `tiko doctor --probe`.
   - Uji: `tiko_cli_test.dart` (parse `--smoke`), smoke langsung di temp dir.
3. **Auto-bootstrap sandbox lokal** — ✅: `install.sh` mendeteksi `bwrap`/`docker` dan bila absen memandu satu perintah (`sudo apt-get install -y bubblewrap`) + alternatif `sandbox.allow_host_exec`; `doctor` check `sandbox` tetap memberi instruksi setara saat runtime.

## 3. Fase F2 — Coding agent kelas Claude Code

1. **Repo map + `code_context`** — ✅ bagian 1: `CodeContextTool` (risk low, parallelSafe) — action `map`/`find`/`refs` via regex parser per bahasa (Dart class/mixin/enum/extension + top-level function; Python def/class; JS-TS function/class; Go/Rust/Java/Kotlin terindeks) di atas workspace, stateless (pindai ulang tiap panggilan), guard `maxFiles=2000`/`maxFileSize=256KB`/junk-dir skip, path jail PathSafety, limit 1-50. Terdaftar di `tiko_runtime.dart`. Uji: `code_context_test.dart` (map/find/refs/fail-closed/path keluar/subdir).
2. **Git toolset aman** — ✅ bagian 1: `GitCommandRunner` (argv array, `runInShell: false`, timeout 30s, jail `-C workspaceRoot`) + `git_status`/`git_diff`/`git_log` (read-only) + `git_commit` (risk medium; message 1-200 char tanpa kontrol char; hanya staged atau pathspec eksplisit tervalidasi; tanpa amend/force; fail-closed bila tidak ada yang distage). Uji: `git_tools_test.dart` (7 skenario).
3. **Edit loop guard** (opsional per config `agent.edit_loop_verify`, default false) — ✅: `EditLoopGuard` di `agent_core` — setelah `patch_file` sukses, seluruh tool lain ditahan fail-closed (hasil error ke model, bukan eksekusi) sampai `verify_project` sukses; state di-reset tiap turn; tool yang gagal verifikasi tetap menahan. Terintegrasi `AgentLoop(editLoopVerify:)` di jalur chat runtime; guard blok tercatat di audit sebagai denial. Uji: `edit_loop_guard_test.dart` (state machine 5 + integrasi loop 2).
4. **Selesaikan wiring `IdeIntegrationTool`** — ✅: konfigurasi `agent.ide_integration` (default false, fail-closed); saat aktif, tool terdaftar di runtime dengan `ToolRegistry` nyata — daftar tool ACP (`listTools`,capabilities,resources) dibaca **live** dari registry (termasuk tool MCP/script/script-tools yang dimuat belakangan) via `ToolRegistry.all`. Uji: `ide_integration_registry_test.dart` (listing live, executeTool via registry, factory), `tiko_config_test.dart` (parse kedua flag).

## 4. Fase F3 — Debugging superior (diferensiasi)

1. **Auto-recall error memory**: ContextBuilder menarik sampai 3 kesalahan mirip dari `ErrorMemoryStore` (pola `MemoryNudgeEngine` yang sudah ada) — agen mengingat bug lintas sesi.
2. **Tool `log_probe`** (read-only, fail-closed): tail/grep log di `data/logs` + journald opsional, terintegrasi `TurnInspector` → agen menganalisis jejak run-nya sendiri.
3. **Post-mortem procedural**: reflection engine menulis "lesson" ke layered memory (procedural) setelah verify gagal 2× lalu sukses.

## 5. Fase F4 — Riset unggul

1. **Multi-putaran `deep_research`** — ✅: setelah review pertama, kritik reviewer memicu `refine` terarah (`_refinePlannerPrompt` → query BARU anti-duplikat → gather slot `r<n>q<i>` → re-sintesis → re-review), maks 2 putaran (`maxRefineRounds` 0..2) dengan budget guard `tokenBudget` (runtime: 60k eco / 300k standard). default `maxRefineRounds: 0` = perilaku lama (kompatibilitas). Event: `research.refine_started|refine_planned|refine_noop|refine_failed`; catatan review efektif = hasil review terakhir.
2. **Wire `verify_claims` (evidence ledger) ke laporan riset** — ✅: stage `__verify` (opt-in `verifyClaims`, diaktifkan di runtime) mengecek ulang ≤3 klaim utama dengan tool riset, mengikat bukti via `claim`, lalu `verify_claims`; hasil jadi bagian `## Verifikasi Klaim` laporan; gagal/`VERIFIKASI_TIDAK_TERSEDIA` bersifat jujur tidak menggagalkan laporan. `claim`/`verify_claims` masuk allowlist tool riset (`defaultResearchTools`).
3. **Dedupe sumber + export markdown/PDF** — ✅: `dedupeSources` (fragment + parameter pelacakan `utm_*`/`fbclid`/`gclid`/`msclkid`/`ref` dibuang, trailing slash rata, case-insensitive, idempoten) diterapkan pada laporan final; ekspor PDF pure-Dart tanpa dependensi (`research_pdf.dart`, `buildPdfReport` → A4 Helvetica multi-halaman) disimpan best-effort `reports/riset-<id>.pdf` (`ResearchRunStore.savePdfReport`, field `pdf_name` additive + `refine_rounds`); digest job riset menyertakan jalur PDF; tool `deep_research` menampilkan `pdf=`.

## 6. Fase F5 — Otonomi & scheduling

1. **`context_from` chaining antar-job** (gap terdok `docs/13` §1).
2. **Digest proaktif harian** ala Pulse/Hermes (cron + riset + gateway yang sudah ada).
3. **Watcher job**: probe periodik (`verify_project`/URL) yang memicu turn agen hanya saat status berubah.

## 7. Fase F6 — Penuntasan integrasi (tanpa menghapus apa pun)

1. **Smart-home wiring user-facing** — implemented dengan batas (`docs/131`): tool `smart_home` dan REST list/get/execute ter-register; execute REST sekarang wajib approval broker yang sama. Home Assistant/eWeLink memiliki push event dengan reconnect, Tuya/Google SDM memakai polling fallback. Flutter memiliki detail perangkat, quick control, real-time subscription, dan CRUD automasi durable untuk trigger perangkat/cron dengan aksi notify/AI/device command. QA kredensial dan perangkat nyata tetap host-only.
2. **Voice breadth** (TTS/STT provider) dan **adapter memori cloud first-class** — gap `HERMES-TOOLS-GAP-ANALYSIS-2026-11-20.md` §"Yang masih gap".
   - STT MiniMax (`POST /v1/speech_to_text`, model `asr-1.0`) ditambahkan ke fallback chain `SttClient` (Groq Whisper/Mistral/ElevenLabs/xAI/DeepInfra sudah ada sebelumnya); wiring env per-provider di agentd (`GROQ_API_KEY`, `MISTRAL_API_KEY`, `XAI_API_KEY`, `ELEVENLABS_API_KEY`, `DEEPINFRA_API_KEY`, `MINIMAX_API_KEY`, `STT_LOCAL_COMMAND`).
   - STT **Gemini** (`POST /v1beta/models/{model}:generateContent`, audio `inline_data` base64, header `x-goog-api-key`) — provider terakhir dari daftar Hermes: chain STT kini `local`, `local_command`, `groq`, `openai`, **`gemini`**, `mistral`, `xai`, `elevenlabs`, `deepinfra`, `minimax` (model default `gemini-2.0-flash`, override env `GEMINI_STT_MODEL`); wiring env agentd `GEMINI_API_KEY`.
   - Adapter memori cloud (RetainDB/ByteRover/Supermemory) sudah tersedia di `agent_memory`; tidak ada pekerjaan tambahan.
3. **A2UI tersisa (E9 Video/Audio, katalog chart lanjutan)** — hanya bila keputusan `docs/14` diubah (video_player) / opsional.

## 8. Fase F7 — Keunggulan kompondensal

1. **Eval harness rilis**: batch + trajectory export (sudah implemented, `docs/12` P5) → eval regresi otomatis per rilis; skor guard/skill jadi gerbang CI — ✅ selesai (pendekatan offline-first, keputusan pengguna):
   - Gerbang guard: harness prompt-injection Indonesia (40 kasus deterministik, tanpa LLM) di `agent_security` — `injection_eval_test.dart` (akurasi 100% dicegat CI).
   - Gerbang task: `eval_gate.dart` (part tiko_runtime) — `EvalTaskSpec` + `parseEvalTasksJsonl` + `runEvalGate` (urutan deterministik, alasan gagal eksplisit, skor pass-rate, `gate_passed`); dataset emas `test/fixtures/eval_golden.jsonl` dijalankan atas runtime + provider `mock` (skenario `assisted`, 100% offline).
   - `scripts/eval_gate.sh`: tahap offline dulu; bila gagal dan `TIKO_EVAL_LIVE_CONFIG` diset, fallback ke eval live provider LLM asli (`TIKO_EVAL_LIVE=1`, fixture `eval_live.jsonl` success-only, 3 task beranggaran) — sesuai keputusan "offline first, fallback token provider asli".
   - CI: langkah khusus "Eval gate (F7.1, offline deterministik)" di workflow `ci.yml` (job dart).
2. **Cost/token observability per user/channel** di halaman Runs (agregasi dari `TurnInspector` + persist) — ✅ selesai:
   - `packages/tiko_runtime/lib/src/cost_ledger.dart`: `CostEntry` + `CostLedger` (persist JSONL `turn_costs.jsonl`, atomic tmp+rename, tail-trim 5.000 entri, skip baris korup fail-soft); `summary({group_by: user|channel|day, days})` mengembalikan total + bucket terurut token.
   - Wiring runtime: `chatWithStatus` mencatat setiap turn user-facing (turn internal `internalCommand: true` dilewati), deterministik (di-await), fail-soft via event `cost.record_failed`.
   - REST: snapshot `GET /v1/runs` kini menyertakan blok `cost` (pass-through `turnInspectorSnapshot`).
   - Web UI: kartu "BIAYA/TOKEN (7 HARI)" di halaman Runs (total + tabel top bucket, parsing defensif di `apps/agent_flutter/lib/data/models.dart`).
3. **Dukung diferensiator yang sudah berjalan**: sandbox fail-closed + approval + audit yang lebih ketat dari kebanyakan agen (dipertahankan), scheduler tahan DST, A2UI generative-UI.

## 9. Fase F8 — Otonomi aman bertingkat (security UX)

Masalah: user baru menghadapi friksi konfirmasi berulang (`verify_project` selalu high meski read-mostly, allowlist shell tidak mencakup toolchain dev, konfirmasi identik tak pernah diingat) sementara mode `auto` justru MENOLAK tool high alih-alih menanyakan.

Prinsip desain: turunkan FREKUENSI konfirmasi, jangan hapus lapisan mediasi host. Semua lapisan tetap berjalan: ShellPolicy (metachar), jail workspace PathSafety, taint C-03, audit, capability token.

1. **`security.profile` (F8.1)** — ✅: preset `strict` (default, perilaku lama), `standard`, `trusted_workspace` di `tiko_config.dart`; preset hanya mengisi field yang TIDAK diset eksplisit di `security.*` (nilai eksplisit selalu menang).
   - `strict`: mode `ask`, allowlist bawaan (`ls/cat/git status/pwd/echo`), tanpa override.
   - `standard`: mode baru `guided` (medium/low auto; high SELALU dikonfirmasi, never auto; shell di luar allowlist dikonfirmasi — bukan ditolak; metachar tetap ditolak keras) + allowlist toolchain dev (`dart`, `flutter`, `make`, `cmake`, `gcc`, `g++`, `clang`, `javac`, `java`, `go`, `cargo`, `rustc`, `npm`, `node`, `npx`, `python`, `python3`, `pip`, `pip3`, `pytest`, `grep`, `wc`, `head`, `tail`, `find`, `git status/diff/log`) + `risk_overrides: {verify_project: medium}`.
   - `trusted_workspace`: seperti `standard` plus `require_confirm` dikosongkan (medium sudah auto; high tetap dikonfirmasi oleh gate).
   - Profil tidak dikenal → fallback `strict` + issue non-fatal.
2. **`security.risk_overrides` (F8.1)** — ✅: map `tool -> low|medium|high|critical` divalidasi (label tak valid → issue non-fatal + entri diabaikan), diteruskan ke `MatrixPermissionGate.riskOverrides` (runtime + Tirith); override diterapkan terhadap risiko efektif strictest-of, kepemilikan operator di luar jail workspace.
3. **Approval-remember (F8.2)** — ✅: `approval_rules.dart` (part tiko_runtime) — setelah confirm `y`, CLI bertanya "Ingat aksi ini? [t]idak / [s]esi / [w]orkspace"; rule session in-memory (per sesi), rule workspace persist `data/approval_rules.json` (fail-soft, entri korup dilompati); match = tool sama + prefix perintah shell penuh yang diingat (`flutter test` tidak mengizinkan `flutter clean` otomatis); gate tetap berjalan — hanya prompt identik yang di-skip.
4. **`execute_code` polyglot (F8.3)** — ✅: `ExecutionLanguage` kini 9 bahasa (python, javascript, bash, dart, java, go, c, cpp, rust) dengan docker image resmi per bahasa; bahasa interpreted langsung dijalankan (`java script.java` single-file, `go run`), bahasa compiled (C/C++/Rust) memakai model compile-then-run satu langkah di temp dir (binari tidak pernah jatuh di workspace); `LocalCodeExecutionProvider.interpreterAvailable()` probe ketersediaan untuk fail-soft; `allowedLanguages` default kini semua bahasa (mediasi tetap via sandbox/docker/host-exec opt-in + gate high);
   - Uji: `polyglot_execution_test.dart` — eksekusi nyata per bahasa yang tersedia di host (fail-soft bila tidak), model enum, fail-closed `allowedLanguages`, schema enum lengkap.
5. **Registry 100 bahasa (F8.3b)** — ✅: `language_registry.dart` — `LanguageSpec` data-driven (bukan enum): **+43 bahasa didukung** di luar 9 inti (C#, TypeScript via strip-types, SQL/sqlite, PHP, Swift, Kotlin, R, Ruby, Lua, PowerShell, Perl, Haskell, Julia, Elixir, Clojure, Groovy, F#, Scala, Fortran(gfortran), COBOL(cobc), Ada(gnat), Objective-C, Common Lisp(sbcl), Scheme(guile), Prolog(swipl), Erlang(escript), OCaml, Crystal, Nim, Zig, D(dmd), Smalltalk(gst), Verilog(iverilog+vvp), Modula-2(gm2), Racket, Forth, Io, Factor, J, PostScript(gs), Awk, Tcl, FreeBASIC, Gambas, Pascal(fpc), **Brainfuck via interpreter built-in Dart**); ~40 bahasa proprietary/GUI/mainframe (ABAP, Scratch, Apex, Solidity, RPG, Natural, PL/I, dsb.) **ditolak eksplisit dengan alasan** — bukan error kabur; alias umum (`c++`, `c#`, `golang`, `standard ml`, dsb.); eksekusi registry via `sh -c` template `{file}` dengan cwd temp dir (artefak `tiko_prog` tidak jatuh ke workspace); docker image resmi per bahasa yang ada; `allowedLanguageNames` whitelist opsional; fail-soft toolchain absen (probe PATH, tanpa eksekusi).
   - Uji: `language_registry_test.dart` (11) — daftar 100 bahasa user semuanya terwakili, alias, BF hello-world + kap langkah, whitelist, fail-closed unsupported.
6. **Provisioning toolchain otomatis (F8.4)** - ✅: `toolchain_recipe.dart` (part tiko_runtime) - katalog `kToolchainRecipes` (52 biner) memetakan setiap interpreter/compiler enum F8.3 + registry F8.3b ke paket apt Debian/Ubuntu atau hint manual (installer ofisial) untuk bahasa tanpa paket baku (dart, swift, kotlin, julia, crystal, zig, dmd, dotnet, pwsh, scala, groovy, io, factor, j);
   - `buildToolchainPlan()` scan PATH host (injeksi environment untuk uji) lalu membagi missing menjadi `aptInstallable` (group install satu command) dan `manual`; aptCommand tanpa duplikasi paket + prefix sudo bila non-root;
   - `doctor` kini menambahkan check `toolchains` (WARN bila ada toolchain registry absen, dengan arah provisioning); `tiko doctor --fix` HUMAN-IN-LOOP: tampilkan rencana, konfirmasi [y/N] dulu, lalu `sudo apt-get install -y` group install dengan stdio inherited; dry-run via `--json` (rencana dicetak tanpa instalasi); CLI parse `--fix` di `tiko_cli.dart`;
   - `applyToolchainPlan` fail-soft: confirm=false → dibatalkan tanpa instalasi; non-Linux / apt-get hilang → pesan manual yang jelas; setelah apt, hint manual tetap dicetak untuk biner yang belum tercakup;
   - Uji: `f8_toolchain_test.dart` (13) - invariant resep (apt ATAU manual, cakupan semua biner registry), scan PATH mock (single dir, multi segmen), aptCommand (sudo/dedup), apply flow (kosong/batal/dry-run).
7. **FFI in-process tetap ditolak** — dengan alasan arsitektur yang sama seperti `video_player` (docs/14): artefak eksekusi bersifat sementara; polyglot lewat proses/container terpisah.

## 10. Fase F9 — Rekomendasi benchmark agent (S19)

Sumber: analisis perbandingan vs 28 AI agent (Claude Code, Codex CLI, Cursor, Devin, OpenHands, dll.) — item yang menutup gap paritas dengan leverage tertinggi. Terimplementasi additive, fail-closed, tanpa dependensi baru:

1. **`code_search` (agentic retrieval)** — BM25-lite atas chunk jendela baris + normalisasi camelCase/snake_case + boost definisi simbol; dipakai model untuk "di mana X dibuat/dipakai" tanpa membaca sekian file; pola `code_context` (scan-fresh, stateless, jail path).
2. **Compat SSE token-level + usage nyata** — `/v1/chat/completions` `stream: true` via `onMessageWithProgress` (delta token per chunk, role di chunk pertama, `[DONE]` terminator); `chat.usage` (agentd: dari `ChatRunResult.tokensUsed` runtime) → `total_tokens_reported` (pengganti estimasi len/4 di field tambahan, field lama tetap).
3. **`verify_project auto` (verifier-first)** — deteksi manifest project → kandidat perintah verifikasi analyze/check read-only; kandidat tanpa toolchain dilompati (ProcessException diperiksa `VerifyOutcome.processError`), semua kandidat mati → pesan jujur + hint `tiko doctor --fix`.
4. **`tiko eval harvest` (self-improvement loop)** — trajektori sukses → golden eval JSONL (dedupe prompt, non-internal, anti-timpa) → diputar ulang oleh `tiko eval`/`eval replay` sebagai gerbang regresi.

Defer eksplisit (butuh infrastruktur eksternal / artefak terpisah, menunggu arahan): computer-use headless (screenshot/klik desktop — butuh infra display + desain approval baru), benchmark publik SWE-bench (dataset eksternal + etika lisensinya), ekstensi editor ACP (repo artefak VS Code terpisah).

## 11. Fase F10 — S20 penutup gap defer eksplisit (S20)

Tiga item yang sempat didefer di fase F9 kini terealisasi additive tanpa dependensi baru:

1. **`computer_use` headless (S20-A)** — kontrol desktop GUI via `xdotool`/`scrot`/`import`/`pyautogui` (screenshot, click, type, key, scroll), semua spawn argv array tanpa interpreter shell; engine tidak tersedia → jawaban jujur + hint provisioning, bukan error kabur; jail screenshot `data/screenshots/`; **default off** (`agent.computer_use: true` untuk aktif) dan risk `high` (approval PermissionGate per aksi).
2. **SWE-bench replay (S20-B)** — dataset JSONL resmi diterjemahkan menjadi kasus eval (`specsFromSwebenchFile`: fail-soft baris korup/kosong, sanitasi id, subset repo, limit ≤200) lalu diputar `runSwebenchReplay` dengan gate + baseline regresi seperti replay trayektori; CLI `tiko eval swebench`.
3. **Ekstensi editor VS Code (S20-D)** — `editors/vscode-tiko/`: chat webview tersambung SSE `/v1/messages` agentd (delta token-level, status tool live, usage, cancel turn, kirim seleksi); artefak terpisah, di luar CI Dart, build manual npm/tsc.
4. **Usage split (S20-C)** — rincian `promptTokens`/`completionTokens` mengalir end-to-end: `BudgetGuard` → `AgentLoop.lastPromptTokens/lastCompletionTokens` → `ChatRunResult` → frame `chat.usage` (WS + SSE) → `prompt_tokens_reported`/`completion_tokens_reported` di `/v1/chat/completions`.

## 12. Fase F11 — Otonomi mandiri V1 (self-update + service)

Masalah: agen punya organ otonomi (self-evolution, tool_maker, bot_manage,
scheduler) tetapi tidak bisa menopang dirinya sendiri — update masih manual dan
daemon mati saat reboot/logout.

1. **`tiko update`** — ✅: modul `apps/tiko/lib/self_update.dart`. Urutan
   fail-closed: precheck repo (git valid + working tree bersih — kotor/divergen
   ditolak) → up-to-date check (HEAD == origin → no-op idempoten tanpa ESTOP) →
   ESTOP engage (reason `self-update`; release di akhir; ESTOP milik user tidak
   disentuh) → `git merge --ff-only` → `pub get` → compile SEMUA biner dulu ke
   `build/` (satu gagal → abort sebelum install; biner terpasang utuh) →
   install atomik (tmp + rename ke prefix, default `~/.local/bin`) → smoke
   `--help` per biner (timeout 30s) → restart daemon hanya bila sebelumnya
   berjalan (gagal restart dilaporkan, update tetap sukses). Opsi: `--prefix`,
   `--no-restart`, `--dry-run` (tanpa efek samping sama sekali). Never-raises:
   semua kegagalan jujur di `SelfUpdateReport` JSON.
   - Uji: `apps/tiko/test/self_update_test.dart` (9) — parse, urutan langkah,
     bukan-repo/tree-kotor/up-to-date/dry-run/branch-hilang/compile-gagal/
     sukses end-to-end/ESTOP eksisting/ProcessException.
2. **Service systemd** — ✅: `deploy/tiko-agentd.service` (unit user):
   `ExecStart=%h/.local/bin/agentd --api`, `Restart=on-failure` + `StartLimitBurst`
   (5/300s — gagal berulang berhenti, tidak crash-loop diam-diam),
   `NoNewPrivileges`, `PrivateTmp`, `LD_LIBRARY_PATH=%h/.local/lib` untuk
   libsqlite3 lokal. Panduan install + linger di INSTALL.md §7a.

Lanjutan otonomi (rencana, urutan leverage mengikuti prinsip §0.4):

- **V2 — Independensi model penuh**: ✅ fondasi sudah ada — embedding lokal
  `OllamaEmbedder` (`memory.embed`) + tipe provider `llamacpp` (adapter
  `llama-server`, tanpa API key); ✅ orkestrasi training loop: `tiko training
  cycle` (build dataset → baseline eval suite → trainer eksternal opt-in
  `--trainer-cmd` argv tanpa shell + `--yes` → laporan + langkah gerbang
  `eval suite --baseline`). Sisa: konversi otomatis MLX→GGUF tetap manual via
  trainer (docs/21 §5 T2).
- **V3 — Otonomi tujuan**: ✅ selesai — papan misi (§13): scan sinyal
  kegagalan nyata → proposal misi ke backlog Kanban; eksekusi tetap lewat
  PermissionGate per security profile.
- **V4 — Self-dev loop**: ✅ selesai — tool `self_dev` (§14): branch → gate
  eval replay → push → PR → CI; perbaikan lanjutan dikerjakan agen dengan
  tool coding existing (patch_file, verify_project) di atas laporan CI.
- **V5 — Ekonomi otonomi**: ✅ selesai — policy router ekonomi (§15):
  auto-downgrade ke model lokal saat kredit mendekati
  `agent.daily_credit_limit_usd`.

## 13. Fase F12 — Otonomi tujuan V3 (papan misi)

Masalah: agen punya scheduler, Kanban, dan error memory, tetapi tidak ada
mekanisme yang mengubah sinyal kegagalan menjadi daftar tujuan baru — agen
bereaksi hanya saat diminta, tidak pernah mengusulkan sendiri apa yang perlu
dikerjakan berikutnya.

1. **Mission scan deterministik** — ✅: modul `packages/tiko_runtime/lib/src/mission_board.dart`
   (part file). `collectMissionSignals` membaca state nyata tanpa LLM:
   `Job.failureStreak >= 2` (`job_failure_streak`), kartu Kanban state
   `failed` (`kanban_failed`), entri error memory `hits >= 3` top-3 by hits
   (`error_repeat`).
2. **Turn analisis LLM tanpa tool** — ✅: `runMissionScan` pada `TikoRuntime`
   mengirim prompt sinyal via `chatWithStatus` (`sessionId: mission:scan`,
   `toolFilter: {}`, `internalCommand: true`, budget kecil: maxIterations 2,
   maxToolCalls 0). Model diminta balas array JSON
   `[{"title", "reason", "priority"}]`.
3. **Parser fail-closed** — ✅: `parseMissionProposals` — strip code fence,
   ambil `[`..`]` terluar, validasi title 5..120 char, reason ≤ 500, priority
   normalisasi `low|medium|high`, dedupe case-insensitive, cap `maxProposals`
   (1..5). Input jelek apa pun → daftar kosong.
4. **Fallback deterministik** — ✅: LLM gagal/invalid →
   `fallbackMissionProposals` mengubah sinyal langsung jadi misi (judul per
   jenis sinyal, job failure streak = priority high). Tidak ada misi tanpa
   bukti.
5. **Tulis ke Kanban** — ✅: kartu `Misi: <title>` (createdBy
   `mission-scan`, state backlog) di `data/kanban.json` (lock lintas proses);
   dedupe terhadap kartu `Misi:` existing — scan berulang idempoten
   (`skipped_existing` dilaporkan). Event `mission.scan` (awal) dan
   `mission.proposed` (akhir) di EventBus.
6. **Pemicu** — ✅: tool `mission_board` (aksi `scan`, risk medium) bisa
   dipicu dari chat biasa atau scheduled job tanpa menyentuh scheduler
   handler; CLI `tiko mission scan [--max N]` dan `tiko mission list`.
   - Uji: `packages/tiko_runtime/test/mission_board_test.dart` (15) — sinyal
     per sumber, parser fail-closed (fence/JSON rusak/entri invalid/dedupe/
     cap), fallback, end-to-end runtime mock (tanpa sinyal, fallback +
     kartu, dedupe scan kedua, tool terpasang, aksi tidak dikenal).


## 14. Fase F13 — Self-dev loop V4 (branch → gate → push → PR → CI)

Masalah: agen bisa mengusulkan misi (V3) tetapi belum bisa mengerjakan
perubahan kode pada repo sendiri sampai jadi PR dan membaca hasil CI —
lingkaran pengembangan diri belum tertutup.

1. **Tool `self_dev`** — ✅: modul `packages/tiko_runtime/lib/src/self_dev.dart`
   (part file), risk high (approval-gated sesuai security profile). Aksi:
   - `status` — branch, dirty, ahead/behind dari `git status --porcelain -b`.
   - `branch` — buat branch dev (`name` disanitasi `[A-Za-z0-9._/-]`, tanpa
     `..`/`.lock`); working tree kotor ditolak (fail-closed).
   - `commit` — `add -A` + `commit -m` (pesan disanitasi satu baris, cap
     200 char); commit di `main`/`master` ditolak.
   - `gate` — jalankan gerbang regresi `runBenchmarkReplay` (trayektori +
     overlay + baseline) dan kembalikan laporan JSON.
   - `push` — **fail-closed**: wajib lulus gerbang regresi (perbandingan
     `comparison.gate_passed` bila ada baseline, else `gate_passed`) sebelum
     `git push -u origin <branch>`; bypass hanya dengan
     `allow_ungated: true` eksplisit; push dari `main`/`master` dan tree
     kotor ditolak.
   - `pr` — draft PR via GitHub REST `POST /repos/{o}/{r}/pulls` (owner/repo
     dari `git remote get-url origin`; token env `GITHUB_TOKEN`/`GH_TOKEN`
     — tanpa token ditolak fail-closed; HTTP 422 dilaporkan jujur).
   - `ci` — baca combined status + check-runs untuk sha/branch, ringkasan
     state + daftar check.
2. **Peran eval harvest/replay sebagai gerbang** — ✅: baseline dipanen di
   `main` via `tiko eval harvest`/`eval suite`; sebelum push, replay
   trayektori dibandingkan baseline — regressed apa pun memblokir push.
   Perbaikan gagal-CI dikerjakan agen dengan tool coding existing
   (`patch_file`, `verify_project`, `code_loop`) memakai laporan `ci`.
3. **Keamanan** — ✅: semua git lewat `Process.run` argv tetap tanpa shell
   (pola `WorktreeManager`); HTTP default `dart:io` HttpClient (tanpa
   dependensi baru, ter-inject untuk test); token tidak pernah dicatat;
   semua aksi never-raises dengan laporan jujur.
   - Uji: `packages/tiko_runtime/test/self_dev_test.dart` (19) — status/
     branch/commit lokal (sanitasi ref, tree kotor, tolak main), gerbang
     fail-closed (tanpa runner, gerbang gagal, `allow_ungated`), PR/CI
     fake-http (201, 422, agregasi check-runs), remote non-GitHub, aksi
     tidak dikenal.


## 15. Fase F14 — Ekonomi otonomi V5 (auto-downgrade ke model lokal)

Masalah: agen sudah mandiri (self-update, misi, self-dev) tetapi tetap
bergantung kredit cloud — saat `agent.daily_credit_limit_usd` habis,
seluruh otonomi berhenti. Belum ada mekanisme yang menjaga agen tetap
berjalan dengan model lokal ketika kredit mendekati habis.

1. **Policy router ekonomi** — ✅: modul
   `packages/tiko_runtime/lib/src/credit_economy.dart` (part file).
   `CreditEconomyRouter extends Router` override `route()`: bila
   `spentToday >= downgradeRatio × dailyLimitUsd` (limit > 0), routing
   dipreferensikan ke provider lokal. Jujur dan fail-open:
   - provider lokal bermasalah (circuit breaker open / cooldown) →
     `_pickPrimary` fail-open ke provider sehat lain — policy tidak pernah
     memaksa trafik ke provider tidak sehat;
   - tanpa provider lokal terdaftar → keputusan asli (tanpa downgrade).
2. **Deteksi provider lokal** — ✅: prioritas config eksplisit
   `agent.economy.local_provider` (wajib terdaftar), lalu auto-detect
   provider enabled dengan tipe `ollama`, `ollama_native`, atau `llamacpp`;
   tidak ada → policy tidak aktif.
3. **Config** — ✅: `agent.economy` (parser fail-open, nilai invalid →
   default): `enabled` (default **false** — opt-in konsisten konvensi
   fail-closed), `downgrade_ratio` (default 0.8, clamp 0.1..1.0),
   `local_provider` (default null = auto-detect).
4. **Semantik penghormatan** — ✅: `preferredProviderId` eksplisit pemanggil
   mengalahkan policy (keputusan per-turn lebih spesifik); slash command
   tetap tier 0 ke default (tidak didowngrade); event `economy.downgrade`
   (`from`/`to`/`spent_usd`/`limit_usd`/`ratio`) sekali per aktivasi —
   `from` dihitung dari baseline routing nyata di turn aktivasi (slot probe
   baseline dilepas, tidak dieksekusi); reset otomatis saat rollover hari
   (re-aktivasi memancarkan event baru).
5. **Uji** — ✅: `packages/tiko_runtime/test/credit_economy_test.dart` (15) —
   policy mati identik Router biasa, di bawah ambang, downgrade + event
   sekali, tanpa lokal / id tak terdaftar, limit 0, preferensi eksplisit,
   slash command, rollover hari (reset + event ulang), parse config
   (default/clamp/invalid), wiring runtime end-to-end via `routeExplain`
   (economy on + off).

Dengan ini roadmap otonomi V1–V5 lengkap: agen dapat bertahan (self-update),
melatih diri (training cycle), mengusulkan tujuan (mission board),
mengerjakan perubahan kode sendiri (self-dev loop), dan bertahan hidup
secara ekonomi dengan model lokal saat kredit menipis.


## 16. Fase F15 — Otonomi bot & jadwal (bot-job autonomy, paritas swarm)

Masalah: bot dan schedule job sudah bisa dibuat/diubah/dihapus via tool
(`bot_manage`, `schedule_job`) dan REST (`/v1/bots`, `/v1/jobs`), tetapi
keduanya masih saling lepas: job selalu dijalankan agen tanpa persona, bot
pause tidak punya efek ke pipeline otomatis, dan diskusi/kerja sama antar-bot
belum ada. Bot belum bisa berjalan otonom, bersama, dan kooperatif.

1. **Job↔bot binding** — ✅: `Job.bot` (id bot opsional) di
   `packages/agent_scheduler/lib/src/job_store.dart` — divalidasi
   fail-closed (pola sama dengan `BotProfile`), persisten di `jobs.json`,
   di-load ulang jujur (JSON invalid → load error, bukan silent). Runtime
   menjalankan job ter-bind via funnel sesi ter-bind: persona, model,
   allowlist, dan budget bot berlaku penuh; bot hilang/pause = run gagal
   dengan pesan eksplisit; `bot` dikosongkan melepas binding otomatis.
2. **CRUD penuh bot oleh AI** — ✅: `bot_manage` (tool model) dan
   `POST/PATCH/DELETE /v1/bots` (REST) mendukung `paused` (create opsional,
   update) dan `daily_credit_limit_usd` (update; 0 = tanpa limit, di-clear
   dengan mengirim 0) — bot dapat dibuat, diedit, di-pause, di-resume, dan
   dihapus oleh agen maupun user dengan validasi identik.
3. **Pause/resume bot** — ✅: `BotProfile.paused` + limit kredit per-bot
   persisten (`<dataDir>/bots/<id>.json`); turn grup via mention maupun
   sesi ter-bind ditolak saat pause; resume mengembalikan perilaku persis.
4. **Swarm lintas proses** — ✅: `SwarmControl(persistPath: …)` menulis
   snapshot JSON atomik (tmp+rename, best-effort never-raises) ke
   `<dataDir>/swarm/snapshot.json` setiap perubahan state sehingga proses
   lain (GUI, CLI, monitoring host) membaca status run tanpa menyentuh
   memori proses runtime.
5. **Diskusi antar-bot** — ✅: tool `bot_discuss`
   (`packages/tiko_runtime/lib/src/bot_discussion.dart`) — beberapa bot
   berdebat/kolaborasi multi-ronde atas satu topik via persona masing-masing
   (bounded: maks 5 bot, 3 ronde, teks dipotong), lalu satu bot menyintesis
   titik temuan dan ketidaksepakatan. Fail-soft per kontribusi; bot
   pause/tanpa persona ditolak fail-closed.
6. **Uji** — ✅: `packages/agent_scheduler/test/job_bot_binding_test.dart`
   (4), `packages/tiko_runtime/test/bot_discussion_test.dart` (6), tambahan
   `swarm_control_test.dart` (persist), `bot_mode_test.dart`
   (pause/limit round-trip), `http_api_bots_test.dart` (paused + budget).

Dengan ini bot berjalan otonom (job ter-bind dijalankan persona bot penuh),
berjalan bersama (banyak bot + banyak job paralel, status swarm terlihat
lintas proses), dan bekerja sama (`bot_discuss` untuk debat/kolaborasi plus
`bot_team`/Mission Control untuk orkestrasi DAG) — setara fitur "bot teams"
Grok/Claude untuk Tiko.


## 17. Fase F16 — Jadwal orkestra swarm (job↔team binding)

Masalah: F15 membuat job bisa dijalankan satu bot, tetapi kerja sama tim
(planner → DAG paralel → sintesis → review → gate) masih harus dipicu manual
oleh agen. Jadwal belum bisa memicu orkestra swarm secara otonom.

1. **Job↔team binding** — ✅: `Job.team` (id team opsional) di
   `packages/agent_scheduler/lib/src/job_store.dart` — pola id sama dengan
   team REST, divalidasi fail-closed di `add`/`update`/`fromJson`, persisten
   di `jobs.json`, load jujur (invalid → load error). Bersifat eksklusif
   dengan `bot` (set keduanya = run gagal jujur, bukan perilaku diam-diam).
2. **Runtime orkestra** — ✅: handler job di runtime: job ter-bind team
   dijalankan via `runBotTeam(goal: prompt+skill, teamId: …)` — planner,
   node paralel, sintesis, review, gate verifikasi; kegagalan team run =
   `recordFailure` (failure streak, fallback misi tetap bekerja); sintesis
   dicatat ke JobOutputStore (dapat di-chain `context_from`) dan dikirim ke
   channel delivery; event `job.completed` ber-kind `team`.
3. **CRUD penuh oleh AI** — ✅: `schedule_job`/`update_job` menerima
   `team`/`clear_team`; REST `POST/PATCH /v1/jobs` menerima `team`
   (null = clear) dengan validasi identik.
4. **Uji** — ✅: `job_team_binding_test.dart` (4), tambahan
   `http_api_jobs_test.dart` (team + invalid 400),
   `schedule_tool_binding_test.dart` (3: create bot+team, invalid ditolak,
   update ikat/ganti/lepas).

Dengan ini jadwal dapat menjalankan satu bot (F15) ATAU seluruh tim swarm
(F16) secara otonom — "berjalan bersama dan bekerja sama" kini bisa
dipicu waktu, bukan hanya manual.


## 18. Fase F17 — Mission executor (kartu misi dikerjakan otonom)

Masalah: papan misi (F12) hanya mengusulkan — kartu `Misi:` menumpuk di
backlog sampai ada yang mengerjakannya manual. Rantai otonomi belum tuntas:
sinyal → misi → **eksekusi** → hasil.

1. **Mission executor** — ✅: `runMissionExecute` (part file
   `packages/tiko_runtime/lib/src/mission_executor.dart`): pilih kartu misi
   backlog terlama (FIFO) atau `card_id` eksplisit → klaim atomik lintas
   proses (`KanbanBoard.claim`, gagal bila sudah diambil) → satu turn agen
   ber-tool penuh yang bounded (maks 12 iterasi, 40 tool-call, 30k token,
   900 detik; instruksi: laksanakan + verifikasi `verify_project` + ringkas)
   → kartu dimutasi `done`/`failed` dengan ringkasan jujur (clamp 500) →
   event `mission.executing`/`mission.executed`. Never-raises: semua
   kegagalan jadi laporan `MissionExecuteReport`.
2. **Tool** — ✅: `mission_board` kini punya aksi `execute` (opsional
   `card_id`) di samping `scan`; agen (atau job terjadwal yang menuliskan
   prompt) dapat memicu eksekusi kapan pun.
3. **REST** — ✅: `POST /v1/mission/execute` (`card_id` opsional) — 501
   tanpa executor, 400 body invalid, 200 berisi laporan.
4. **Uji** — ✅: `mission_executor_test.dart` (6: tanpa kartu, kartu non-
   misi diabaikan, happy path done+ringkasan, klaim ganda tidak menimpa,
   tool execute end-to-end, card_id tak dikenal jujur) +
   `http_api_mission_test.dart`.

Rantai otonomi kini lengkap: scan (F12) → proposal → eksekusi otonom (F17)
→ hasil terekam di kartu → sinyal kegagalan kartu `failed` kembali jadi
sinyal scan. Loop umpan balik tertutup.

## 19. Fase F18 — Mission autopilot (loop otonom scan→eksekusi tanpa pemicu manual)

Masalah: eksekusi misi (F17) masih butuh pemicu manual (tool `execute` atau
REST `POST /v1/mission/execute`). Otonomi penuh menuntut loop yang berjalan
sendiri secara periodik: scan → eksekusi → istirahat → ulangi.

1. **Engine** — ✅: `MissionAutopilotEngine` (part file
   `packages/tiko_runtime/lib/src/mission_autopilot.dart`): `Timer.periodic`
   dengan interval di-clamp 60..86400 detik; `runTick()` single-flight
   (tick tumpang tindih di-skip, tidak antre); per tick: skip bila disabled
   atau ESTOP engaged (via `pausedOf`), `scanFirst` → `runMissionScan`
   (fail-soft: scan melempar tetap lanjut eksekusi) → eksekusi hingga
   `maxMissionsPerCycle` (clamp 1..5), berhenti lebih awal bila laporan
   `ok == false` (mis. tak ada kartu) → counter jujur
   `ticks/skipped/scans/proposed/executed/failed`. Event
   `mission.autopilot_tick` per siklus. Never-raises.
2. **Config** — ✅: blok YAML `mission_autopilot:` (`enabled` default
   **false** — fail-closed, `interval_sec` default 1800,
   `max_missions_per_cycle` default 1, `scan_first` default true); scalar
   invalid fallback ke default tanpa issue (pola idle compaction F25 lama).
3. **Wiring** — ✅: engine terpasang di `TikoRuntime.create` hanya bila
   provider tersedia DAN `enabled` (pola idleCompaction); callback
   `scan: runMissionScan`, `execute: runMissionExecute`, `pausedOf:
   estop.isEngaged`; start otomatis setelah create; `stop`/`dispose` saat
   runtime ditutup; snapshot terekspos via `missionAutopilotSnapshot()` dan
   muncul di plugin snapshot agentd (`mission_autopilot`).
4. **Uji** — ✅: `mission_autopilot_test.dart` (9): disabled no-op, ESTOP
   skip, siklus penuh counter jujur, `ok == false` berhenti lebih awal,
   scan melempar tetap eksekusi, single-flight, wiring enabled/disabled,
   parser config invalid → default.

Rantai otonomi kini tanpa pemicu manual: timer → scan (F12) → proposal →
eksekusi otonom (F17) → kartu done/failed → sinyal kegagalan kembali jadi
sinyal scan. Sesuaikan interval via YAML; matikan via `enabled: false`
atau ESTOP.

## 20. Fase F19 — Mission governance (kebijakan retensi sinyal + kontrol autopilot)

Masalah: autopilot (F18) memindai sinyal kegagalan tanpa memori — kartu
kanban `failed` yang tak kunjung diperbaiki di-scan ulang di setiap siklus
dan menghasilkan misi tindak lanjut tanpa batas (churn yang membakar
kredit). Operator juga belum punya kontrol runtime atas loop: hanya ESTOP
(berhenti total) atau matikan config lalu restart.

1. **Kebijakan retensi sinyal** — ✅: `MissionRetentionStore` (part file
   `packages/tiko_runtime/lib/src/mission_retention.dart`): state persist
   atomik (`data/mission/retention.json`, tmp+rename) per sinyal
   `kind|source` — `added` (berapa kartu sudah ditambahkan saat sinyal
   hadir) dan `last_add_ms`. `runMissionScan` kini memfilter sinyal
   SEBELUM turn LLM/fallback: over-cap atau sedang cooldown → diblokir dan
   dilaporkan jujur di field baru `MissionScanReport.skippedPolicy`.
   Atribusi konservatif: satu kartu ditambahkan → semua sinyal yang hadir
   dihitung (over-count = lebih sedikit re-proposal = aman untuk kredit).
2. **Config** — ✅: blok YAML `mission_retention:` (`enabled` default
   **true** — protektif; `max_followups_per_source` default 3, clamp
   0..20; `cooldown_sec` default 0, clamp 0..604800).
3. **Kontrol autopilot runtime** — ✅: `MissionAutopilotEngine.pause()/
   resume()` (terpisah dari ESTOP: pause hanya loop autopilot, ESTOP
   menahan semua pekerjaan latar), tick skip dengan alasan `paused`,
   event `mission.autopilot_paused`/`resumed`, snapshot `paused`. REST:
   `GET /v1/mission/autopilot`, `POST /v1/mission/autopilot/pause`,
   `POST /v1/mission/autopilot/resume` (501 tanpa engine). Tool
   `mission_board` aksi `autopilot` (`mode`: status/pause/resume).
4. **Uji** — ✅: `mission_retention_test.dart` (11: unit gate disabled/
   cap/cooldown/file hilang/rusak/snapshot, integrasi scan cap=1 memblokir
   sinyal kedua, policy disabled jalur dedupe lama, pause/resume engine +
   runtime null jujur) + `http_api_mission_test.dart` (+1: GET/pause/
   resume 200 dan 501).

Rantai otonomi kini terkendali: timer → scan (ter-filter kebijakan retensi)
→ proposal → eksekusi otonom → hasil; operator bisa jeda/lanjutkan loop
tanpa mematikan seluruh sistem, dan masalah yang tak kunjung selesai tidak
lagi menghasilkan misi tanpa batas.

## 21. Fase F20 — Mission escalation & self-healing quarantine

Masalah: kebijakan retensi (F19) memblokir sinyal over-cap secara diam —
operator tidak tahu ada masalah yang gagal teratasi berulang, dan entri
kebijakan menumpuk selamanya: job/error yang sudah lama diperbaiki tetap
terkunci bila suatu saat muncul lagi dengan sumber yang sama.

1. **Eskalasi sekali per sumber** — ✅: saat transisi ke over-cap, event
   `mission.quarantined` (key/kind/source/added) dipancarkan SEKALI per
   sumber (flag `notified_at_ms` persist) — bisa ditangkap webhook
   outbound/notifikasi operator; tidak ada spam per siklus.
2. **Observability & reset** — ✅: `entries()` (key, added, last_add_ms,
   notified; terbaru dulu) + `reset({key})` (satu kunci atau semua);
   tool `mission_board` aksi `retention` (`mode`: list/reset, `key`
   opsional); REST `GET /v1/mission/retention` dan
   `POST /v1/mission/retention/reset` (501 tanpa provider, 400 body/key
   invalid).
3. **GC self-healing** — ✅: entri tanpa aktivitas > 14 hari
   (`staleAfterMs`) dibuang otomatis saat gate — sumber yang sudah lama
   tidak menimbulkan sinyal mulai segar lagi bila muncul kembali;
   persist tetap atomik, never-raises.
4. **Uji** — ✅: `mission_retention_test.dart` (+4: eskalasi sekali,
   entries terbaru-dulu + flag notified, reset satu/semua, GC basi;
   total 15) + `http_api_mission_test.dart` (+1: GET retention/reset 200,
   400, 501; total 3).

Rantai otonomi kini berpenyakit-pengendali lengkap: churn dibatasi kebijakan
(F19), kegagalan berulang dieskalasi ke operator (F20), dan kebijakan
menyembuhkan dirinya sendiri lewat GC — sementara operator tetap bisa
melihat dan mereset kebijakan via tool maupun REST.

## 22. Fase F21 — Mission board GUI & CLI (papan misi terkendali dari mana saja)

Masalah: rantai otonomi F12–F20 lengkap di backend, tapi operator hanya
bisa mengendalikannya lewat tool chat atau REST mentah — GUI Flutter
belum punya halaman untuk papan misi/autopilot/retention, dan CLI
`tiko mission` baru `scan|list`.

1. **REST scan** — ✅: `POST /v1/mission/scan` (501 tanpa scanner) —
   pemicu scan kini paritas penuh dengan execute (REST/tool/CLI).
2. **Flutter** — ✅: halaman baru `Mission board` (`mission_board_view.dart`,
   route `missionBoard`, seksi Agents): panel autopilot (status + counter
   jujur, tombol Jeda/Lanjut bila enabled), panel kebijakan retensi
   (entri `key — added N (tereskalasi)` + reset satu/semua), daftar kartu
   misi (chip state backlog/doing/done/failed, tombol Kerjakan hanya untuk
   backlog/failed), tombol Scan; polling/aksi via `AgentRepository`
   (7 method baru) → `AgentApiClient` (`/v1/mission/*`); autopilot/retention
   501 daemon lama dibiarkan null dan ditampilkan jujur.
3. **CLI** — ✅: `tiko mission execute [--card ID]` (exit 1 bila gagal),
   `tiko mission autopilot [status|pause|resume]` (exit 1 bila engine tak
   terpasang), `tiko mission retention [list|reset [--key K]]`.
4. **Housekeeping** — ✅: tabel status fase §1 dilengkapi baris
   F15–F21; docs/05 +2 endpoint.
5. **Uji** — ✅: `mission_board_view_test.dart` (6: empty state, ajakan
   scan, counter + jeda, chip state + tombol Kerjakan selektif, retensi
   reset satu entri, error banner retry) + `http_api_mission_test.dart`
   (+scan 200/501).

Papan otonomi kini terlihat dan terkendali dari GUI, CLI, tool, dan REST —
tanpa ada satu jalur pun yang lebih unggul secara diam-diam.

## 23. Fase F22 — Native FFI opsional (akselerasi fail-closed: Argon2id, BLAS, llama.cpp)

Masalah: beberapa jalur panas murni Dart — derivasi Argon2id (19 MiB × t=2)
memperlambat unlock SecretStore di Termux/perangkat lemah, pencarian cosine
brute-force tumbuh linear dengan korpus, dan inferensi lokal saat ini hanya
bisa via subprocess eksternal. Dart FFI memungkinkan binding native tanpa
mengorbankan portabilitas — asalkan kontrak fail-closed dijaga.

1. **P0 — Argon2id native** — ✅: `agent_security/native_argon2.dart`
   memuat `libargon2.so(.0/.1)` (env `TIKO_ARGON2_PATH`), bind
   `argon2id_hash_raw`; `SecretStore._deriveKey` memakai jalur native bila
   ada, fallback pure Dart identik (Argon2id deterministik — vault lama
   tetap terbuka). Hasil native = pure Dart diverifikasi test.
2. **P1 — Kernel BLAS** — ✅: `agent_memory/native_blas.dart` memuat
   `libopenblas.so.0`/`libblas.so.3` (env `TIKO_BLAS_PATH`), bind
   `cblas_ddot`; `BruteForceVectorIndex.topK` memakainya bila tersedia,
   fallback pure Dart. Library dimuat sekali per proses.
3. **P2 — Inferensi lokal llama.cpp** — ✅:
   `agent_providers/llama_cpp_provider.dart` — `LlmProvider` via FFI
   `libllama.so` (env `TIKO_LLAMA_PATH`): greedy decode (argmax logits,
   tanpa sampler), token loop `llama_decode`+`llama_batch_get_one`,
   generasi di isolate (event loop daemon tidak terblokir), context
   per-panggilan, batas token clamp 1..1024. Param model/context
   diteruskan **opaquely** dari `llama_*_default_params()` (head stabil
   ditulis, tail byte identik) — tahan evolusi struct yang menambah
   field di ekor. Wiring fail-closed: config
   `providers.chat.<id>.type: llama_cpp` + `model_path: <file .gguf>`;
   tanpa library → konfigurasi ditolak dengan pesan jelas. Batas jujur
   v1: raw completion (tanpa chat template), tanpa tool calling/embedding,
   streaming kasar (satu delta).
4. **Prinsip** — ✅: semua binding opsional (library tidak ada → jalur
   pure Dart / provider null), simbol wajib diverifikasi saat load
   (ABI tidak cocok → fail-closed), tidak pernah crash host, tanpa
   dependency build native baru di CI.
5. **Uji** — ✅: `native_argon2_test.dart` (ekuivalensi native vs pure
   Dart bila lib asli ada, roundtrip SecretStore, kontrak C via stub gcc),
   `native_blas_test.dart` (konsistensi topK, ddot vs pure Dart, kontrak C
   stub), `llama_cpp_provider_test.dart` (fail-closed tanpa lib, kontrak
   ABI struct by-value return/pass/override via stub gcc). Stub
   dikompilasi saat test bila gcc tersedia, dilewati diam-diam bila tidak.

Semua jalur native kini akselerator opsional — kehadirannya mempercepat,
ketidakhadirannya tidak pernah mengubah perilaku semantik.

## 24. Fase F23 — Kompaksi delta ACE (playbook bullet anti context-collapse)

Masalah: pipeline persist `/compact` + idle compaction melakukan rewrite
penuh — LLM meringkas ulang seluruh riwayat (termasuk ringkasan lama) setiap
kali. Riset ACE (Agentic Context Engineering, arXiv 2510.04618, ICLR 2026)
menunjukkan pola ini menyebabkan *context collapse* (detail tergerus setiap
generasi) dan *brevity bias* (heuristik domain dibuang demi ringkasan
singkat). Update delta kecil yang digabung deterministik mempertahankan
akumulasi pengetahuan.

1. **Playbook append-only** — ✅: `agent_core/compaction_delta.dart` —
   `DeltaPlaybook` parse/render format persist versi
   `[tiko-delta-playbook/1]` (bullet satu baris + marker `[#covered ...]`
   hash pesan FIFO cap 512). Bullet lama TIDAK PERNAH ditulis ulang.
2. **Distilasi delta saja** — ✅: hanya pesan yang hash sha256-nya belum
   tercakup playbook yang jadi kandidat; LLM auxiliar diminta maksimal 8
   bullet ≤240 char (hanya baris `- ` valid dipakai); tanpa LLM / gagal /
   output invalid → fallback heuristik deterministik (kutipan pesan unseen
   terbaru). Tidak pernah melempar.
3. **Merge deterministik** — ✅: dedupe hash teks bullet, evict FIFO bullet
   tertua saat melewati cap (clamp 8..512, default 96), coverage hash
   dipertahankan. Ringkasan lama non-playbook (warisan kompaksi penuh)
   di-seed jadi satu bullet utuh — pengetahuan lama tidak dibuang.
4. **Wiring** — ✅: `_compactSessionCore` bercabang ke
   `_deltaCompactSessionCore` bila config `agent.delta_compaction: true`
   (default **off**, opt-in) + `agent.delta_compaction_max_bullets`;
   persist via `compactSession` yang sama tanpa perubahan skema store;
   event `context.compacted.delta` ber-statistik. `/compact` manual dan
   idle compaction latar otomatis ikut jalur delta saat aktif.
5. **Uji** — ✅: `agent_core/test/compaction_delta_test.dart` (15:
   parse/render roundtrip, seed warisan, baris asing ditolak, fallback
   heuristik, parsing LLM hanya `- `, bullet lama identik byte-per-byte,
   unseen hash skip, dedupe, evict FIFO cap, LLM gagal → fallback, pesan
   kosong) + `tiko_config_test.dart` (flag default off, parse, clamp).

Semua bullet lama dipertahankan verbatim — kompaksi berulang tidak pernah
menggerus pengetahuan yang sudah terakumulasi.

## 25. Fase F24 — LlamaCppProvider v2 (worker isolate persisten + prompt format)

Masalah: v1 (F22) menjalankan seluruh generasi via `Isolate.run` per
panggilan `chat()` — setiap turn agent membayar spawn isolate +
`llama_backend_init` + **`llama_model_load_from_file`** dari nol. Pada loop
agent (bot/scheduler yang memanggil LLM berkali-kali per menit), pemuatan
model dan prefill mendominasi waktu step (riset agent-loop menunjukkan ~77%
waktu habis di prefill, bukan decode — arXiv 2508.08192). Pointer native
tidak dapat menyeberang antar isolate, sehingga model harus tinggal di satu
isolate yang hidup terus.

1. **Worker isolate persisten** — ✅: `_LlamaWorkerHost` (isolate utama) +
   `_llamaWorkerMain` (top-level, dapat di-spawn). Model dimuat **sekali per
   provider**; context dibuat/dibebaskan per request; protokol JSON-map via
   SendPort/ReceivePort dengan id korelasi; request diproses serial oleh
   event-loop worker (amat cocok untuk decode single-context).
2. **Respon gagal yang rapi** — ✅: kesalahan per-request dikirim sebagai
   result `ok:false` (worker tetap hidup); worker mati/crash → semua
   request pending di-fail-kan rapi dan isolate baru di-spawn otomatis pada
   panggilan berikutnya (respawn-on-crash, tanpa deadlock); init gagal
   (lib/model) → pesan `fatal` → `LlmError('native_error')`.
3. **`close()` idempoten** — ✅: worker di-kill dan model terbebas saat
   provider ditutup; dipakai daemon saat shutdown provider lokal.
4. **Format prompt opsional** — ✅: config
   `providers.chat.<id>.prompt_format: plain|chatml` (default `plain` =
   byte-identik format v1 `SYSTEM:/USER:/ASSISTANT:`). `chatml` merender
   template ChatML eksplisit (`<|im_start|>role\n...<|im_end|>`) —
   deterministik dan dapat diuji, tanpa menyentuh ABI.
5. **Keputusan fail-closed yang dipertahankan** — ✅ (dokumentasi jujur):
   - `llama_chat_apply_template` TIDAK di-bind: dua varian ABI simbol
     bernama sama berdampingan antar versi llama.cpp (`(tmpl, chat, ...)`
     vs `(model, tmpl, chat, ...)`) — probing berisiko segfault. ChatML
     opsional adalah jalur amannya.
   - Embedding via FFI tetap tidak tersedia (`embed()` kosong): perlu flip
     flag `embeddings` di tengah `llama_context_params` yang offset-nya
     rapuh antar versi — melanggar prinsip opaque-params.
   - Tool calling tetap `false`; KV-cache lintas-turn dan speculative
     decoding ditunda ke PR lanjutan.
6. **Uji** — ✅: `llama_cpp_provider_test.dart` — stub gcc diinstrumentasi
   (`stub_model_loads`, `stub_last_prompt`, `stub_set_decode_zero`) untuk
   verifikasi end-to-end via worker nyata: dua turn → `stub_model_loads`
   tetap 1 (model tidak di-reload), prompt plain default tak berubah,
   `close()` + chat → respawn (loads 2), provider chatml → prompt
   `<|im_start|>user/...<|im_end|>` (loads 3, worker terpisah); test ABI
   by-value lama tetap utuh.

## 26. Fase F25 — Memori bi-temporal (Zep/Graphiti) + harness LongMemEval-style

Masalah: fakta pengguna berubah seiring waktu (pindah kerja, ganti nomor,
ganti preferensi). Model memori saat ini hanya mengenal satu dimensi waktu
(transaction time: `created_at`) plus TTL — fakta lama yang dikoreksi harus
**dihapus** agar tidak bocor ke jawaban, dan begitu dihapus, pertanyaan
"apa yang benar waktu itu" tidak bisa dijawab lagi. Riset Zep/Graphiti
(arXiv 2501.13956) menunjukkan model **bi-temporal** memecahkan keduanya:
pisahkan event-time (kapan fakta benar di dunia) dari transaction time
(kapan dicatat), dan supersede fakta lama tanpa menghapusnya.

1. **`Fact` bi-temporal** — ✅: `agent_core/models.dart` — field opsional
   `validFrom` / `validUntil` (null = tanpa batas sisi tsb; legacy data
   selalu valid) + `isActiveAt(now)` (`validFrom <= t < validUntil`,
   eksklusif di ujung akhir); `toJson` membawa `valid_from`/`valid_until`.
   Additive — tidak ada pemanggil lama yang berubah perilaku.
2. **SqliteMemoryStore v7** — ✅: migrasi `valid_from`/`valid_until` pada
   `facts` (+ index `facts_valid_idx`); `upsertFact` menyimpan dan
   mempertahankan validity lama saat dedupe (dedupe tidak boleh menghapus
   riwayat); retrieval FTS/LIKE memfilter validity di SQL dengan parameter
   titik waktu; jalur vector memfilter di Dart.
3. **Query point-in-time** — ✅: `searchAt(query, at:, k:, ownerKey:)` —
   hanya fakta yang valid pada [at] (event-time), memungkinkan jawaban
   "di mana saya kerja tahun lalu" setelah fakta lama di-supersede;
   TTL juga dievaluasi pada [at]. `invalidateFact(id, {asOf})` menandai
   berhenti berlaku **tanpa menghapus baris** (id tak dikenal → false).
4. **PersistentMemoryStore (fallback pure Dart) setara** — ✅: roundtrip
   `valid_from`/`valid_until` di facts.json, validity filter di semua
   jalur retrieval (FTS, fallback scan, vector), `searchAt` +
   `invalidateFact` dengan semantik identik.
5. **Harness LongMemEval-style** — ✅: `rag_benchmark.dart` —
   `LongMemEvalFixture/Session/Question` (dari JSON/file, deterministik),
   tipe pertanyaan subset yang relevan: `temporal_reasoning`,
   `knowledge_update`, `abstention`, `multi_session`; abstraksi
   `LongMemEvalMemory` + implementasi referensi `InMemoryTemporalIndex`
   (pure Dart: validitas dua dimensi — fakta belum terekam pada [t] tidak
   terlihat sekalipun event-time-nya mencakup; tie-break fakta termbaru);
   laporan akurasi keseluruhan + per tipe (`toJson` untuk gate CI).
6. **Uji** — ✅: `agent_memory/test/temporal_memory_test.dart` (TM-1..TM-9):
   batas `isActiveAt`, roundtrip toJson, sqlite search-vs-searchAt (skip
   bila libsqlite3 tak ada), invalidateFact (supersede tanpa hapus),
   persistent roundtrip + point-in-time, harness fixture golden akurasi
   1.0, memori bocor terdeteksi (knowledge_update gagal pada store yang
   tidak meng-invalidate), validity dua dimensi + urutan tie-break.

Fakta terkoreksi tidak pernah hilang dari sejarah — dan tidak pernah bocor
ke masa kini.

## 27. Fase F26 — Arsip varian DGM (Darwin Gödel Machine)

Masalah: self-evolution saat ini (B4/F-awal) bersifat **greedy destruktif** —
skill yang metriknya runtuh langsung didemosi ke draft, dan varian skill
yang pernah unggul tidak tersimpan; begitu regresi terjadi (perubahan skill
yang tampak bagus di awal ternyata buruk), tidak ada cara kembali. Riset
Darwin Gödel Machine (arXiv 2505.22954) menunjukkan evolusi self-improving
yang lebih baik menyimpan **arsip varian** lengkap dengan metrik empirisnya,
dan memilih induk (*parent*) secara **non-greedy** — varian lama yang unggul
menjadi *stepping stone*, bukan dibuang.

1. **`DgmVariant` + `DgmVariantArchive`** — ✅: `tiko_runtime/lib/src/
   dgm_archive.dart` (library standalone, diekspor dari barrel).
   `DgmVariant` = snapshot varian: `id` monotonik (`v1`, `v2`, … lanjut dari
   id numerik terbesar — id varian yang ter-eviksi FIFO tidak dipakai ulang),
   `slug`, `parentId` (lineage), `version`/`sha256` (identitas konten skill
   saat snapshot), `meanReward`/`samples`/`successRate` (metrik empiris,
   konsisten dengan bandit engine), `reason` (`initial` | `improved` |
   `regressed` | `quarantined` | `manual`), `createdAt`.
2. **Karakter arsip** — ✅: append-only; persist atomik (tmp + rename,
   best-effort — kegagalan disk tidak pernah melempar); file korup/format
   salah → arsip mulai kosong (runtime tidak pernah mati karenanya); cap
   FIFO `maxVariants` (default 256) — arsip tidak tumbuh tak terbatas;
   `load()` idempoten.
3. **Kueri** — ✅: `history(slug)` (terbaru dulu), `activeVariant(slug)`
   (snapshot terbaru), `bestArchived(slug, {minSamples})` (terbaik berdasar
   `meanReward` dengan gerbang jumlah sampel), `parentCandidate({slug,
   currentMean, minSamples})` — seleksi induk **anti-regresi fail-closed**:
   hanya mengembalikan varian dengan bukti empiris `meanReward >
   currentMean` dan sampel ≥ `minSamples`; tanpa bukti data → null (arsip
   tidak pernah menebak), `report()` (ringkasan per slug untuk eval gate).
4. **Wiring `SelfEvolutionEngine`** — ✅: field `variantArchive` (injeksi
   via `injectedVariantArchive`, default `dataDir/evolution/
   variant_archive.json`); `consolidate()` kini memanggil `_archiveSnapshots()`
   setelah `_recomputeBandits()` — setiap skill dengan `count ≥
   config.archiveMinSamples` (default 3) yang metriknya berubah signifikan
   (≥ 1e-9) sejak snapshot terakhirnya dicatat sebagai `initial` (snapshot
   pertama) / `improved` / `regressed`; `_quarantineCollapsed()` mencatat
   snapshot `quarantined` berisi metrik bandit skill yang didemosi — jejak
   lengkap kenapa dan dengan angka apa. Semua best-effort (try/catch):
   konsolidasi tidak pernah gagal karenanya. Config baru additive:
   `EvolutionConfig.archiveMaxVariants` (256), `archiveMinSamples` (3).
5. **Uji** — ✅: `tiko_runtime/test/dgm_archive_test.dart` (DA-1..DA-10):
   roundtrip persist antar restart, cap FIFO, file korup → kosong tanpa
   lempar, gerbang `minSamples` `bestArchived`, `parentCandidate` menolak
   regresi/sampel kurang/ghost, `history`+`activeVariant` ordering, id unik
   lintas 20 record dengan eviksi (bug id dipakai ulang tertangkap test),
   wiring engine: 3 turn gagal → `initial` lalu 3 turn sukses → `improved`
   lalu 6 gagal → `regressed`, quarantine → snapshot `quarantined` dengan
   metrik bandit, arsip injeksi + `archiveMinSamples` dihormati.

Perbaikan diri tidak lagi destruktif: setiap varian skill yang pernah unggul
tersimpan bersama bukti empirisnya, siap dipakai sebagai induk evolusi
berikutnya — dan regresi selalu punya jalan pulang.

## 28. Fase F27 — Pemulihan non-greedy aktif (rollback varian DGM)

Masalah: F26 hanya **merekam** sejarah varian — arsip berisi bukti varian
unggul, tetapi tidak ada mekanisme yang memakainya. Saat sebuah skill
mengalami regresi (versi baru ternyata buruk), satu-satunya tindakan adalah
demosi ke draft; varian lama yang terbukti unggul tidak pernah dipulihkan.
Inti klaim Darwin Gödel Machine adalah lingkaran penuh: arsip dipakai untuk
memilih induk evolusi berikutnya, sehingga regresi bukan jalan buntu.

1. **Snapshot dapat dipulihkan** — ✅: `DgmVariant` membawa field `body`
   (isi SKILL.md saat snapshot). Snapshot `initial`/`improved`/`regressed`
   dari `_archiveSnapshots()` kini menyimpan body skill; arsip F26 lama
   (tanpa body) tetap terbaca — varian tanpa body tidak dapat dipulihkan
   (fail-closed), jatuh ke jalur quarantine biasa.
2. **Gerbang kandidat lebih ketat** — ✅: `parentCandidate()` menerima
   `minImprovement` (default 0 — perilaku lama utuh) dan `excludeSha256`
   (varian aktif dikecualikan); `bestArchived()` juga menerima
   `excludeSha256`.
3. **`_recoverRegressed()`** — ✅: `self_evolution.dart` — dijalankan
   `consolidate()` setelah `_archiveSnapshots()` dan sebelum quarantine.
   Untuk setiap skill terlacak (bukan draft/retired, sampel ≥
   `archiveMinSamples`): kandidat = varian arsip terbaik dengan
   `meanReward > mean aktif + rollbackMinImprovement` (0.05 — anti-churn
   perbedaan level noise), sha256 ≠ aktif, body tersimpan, body ≠ body
   aktif (anti no-op). Bila lolos: skill diganti ke varian arsip (registry
   `register` — `Skill.body/version/sha256` final, sehingga rollback
   mengganti instance dengan field terjaga), status `trial` + `approvedBy`
   null (perlu persetujuan ulang — konservatif), snapshot `rolled_back`
   dicatat (body LAMA terjaga untuk masa depan, `parentId` = kandidat,
   metrik jujur = mean aktif yang buruk), lesson refleksi + event
   `evolution.rolled_back`. Cap `maxRollbacksPerDay` (default 2) + counter
   harian anti-thrash; skill yang di-rollback dilewati quarantine pada
   pass yang sama.
4. **Quarantine tetap fallback** — ✅: skill runtuh (mean < threshold)
   dengan kandidat layak → dipulihkan (jauh lebih baik daripada demosi);
   tanpa kandidat → didemosi ke draft seperti sebelumnya (perilaku lama
   utuh, test DA-7 F26 tetap hijau).
5. **Config additive** — ✅: `EvolutionConfig.maxRollbacksPerDay` (2),
   `rollbackMinImprovement` (0.05).
6. **Uji** — ✅: `tiko_runtime/test/rollback_recovery_test.dart`
   (RG-1..RG-8): roundtrip body varian, gerbang `minImprovement` +
   `excludeSha256`, rollback penuh saat regresi (body/version terpulihkan,
   status trial, lineage `parentId`, body lama terjaga), skill runtuh
   dengan kandidat dipulihkan bukan didemosi, runtuh tanpa kandidat tetap
   draft, cap harian, anti no-op body identik, payload event
   `evolution.consolidated` membawa `rolled_back`.

Lingkaran DGM kini tertutup: arsip tidak hanya mengingat varian unggul —
engine secara aktif kembali ke sana saat bukti menunjukkan varian aktif
lebih buruk. Perbaikan diri menjadi non-destruktif dan dapat pulih sendiri.

## 29. Fase F28 — Kurikulum otomatis frontier (Voyager)

Masalah: kurikulum lama (Fase 47) hanya **menjadwalkan** skill yang sudah
ada berdasarkan pass-rate benchmark — tidak pernah **membangkitkan tugas
baru**. Voyager (arXiv 2305.16291) menunjukkan kekuatan utama agent yang
belajar mandiri adalah *automatic curriculum*: tugas latihan baru selalu
di-*frontier* kemampuan — cukup sulit untuk menghasilkan sinyal belajar,
cukup mudah untuk bisa diselesaikan — dan dibangun di atas skill yang baru
dikuasai.

1. **`FrontierTask` + `FrontierCurriculum`** — ✅: `tiko_runtime/lib/src/
   auto_curriculum.dart` (library standalone, diekspor dari barrel).
   Tugas = id monotonik (`t<n>`, lanjut dari id numerik terbesar), slug
   sasaran, `kind` (`recover` | `drill` | `extension`), prompt deterministik
   berbahasa Indonesia (tanpa LLM), `difficulty` 0..3, bukti empiris
   (`evidenceMean`/`evidenceSamples`), pasangan komposisi (`partnerSlug`),
   status (`open` | `passed` | `failed`).
2. **Aturan frontier dari bukti bandit** — ✅ (ambang sama dengan kontrak
   quarantine F26/F27 — satu bahasa metrik):
   - `recover` — mean < 0.2 (runtuh): latihan dasar difficulty 0.
   - `drill` — band tengah 0.2..0.8: difficulty naik seiring mean
     (< 0.4 → 1, < 0.6 → 2, sisanya 3).
   - `extension` — mean ≥ 0.8: tugas komposisi dengan skill kuat lain
     (pasangan = mean tertinggi ≥ 0.8, tie-break slug asc; tanpa pasangan
     → drill mahir difficulty 3).
3. **Fail-closed & anti-churn** — ✅: skill dengan sampel < `minSamples`
   (default 3) tidak diusulkan apa-pana; satu open task per skill (tidak
   duplikat); cap global `maxOpenTasks` (32) menjaga frontier fokus; cap
   FIFO `maxTasks` (256).
4. **Persist & kueri** — ✅: atomik (tmp + rename) best-effort, korup →
   kosong tanpa melempar; `next()` deterministik (recover dulu, lalu
   difficulty asc, tie-break id asc); `recordOutcome(id, {passed})` menutup
   tugas sekali (id tak dikenal/tugas tutup → false) + event
   `curriculum.frontier_outcome`; proposal memancarkan event
   `curriculum.frontier_proposed`; `report()` untuk eval gate.
5. **Wiring** — ✅: `proposeFrom(engine, {skills, limit})` membaca bandit
   `SelfEvolutionEngine` langsung; registry opsional untuk nama skill di
   prompt. Tugas bukan eksekusi — hasil nyata tetap lewat `recordTurn`
   engine, sehingga loop belajar tertutup: bukti → tugas → kerja → bukti
   baru → tugas berikutnya yang lebih sulit.
6. **Uji** — ✅: `tiko_runtime/test/frontier_curriculum_test.dart`
   (FC-1..FC-9): recover untuk skill runtuh, drill dengan difficulty
   sesuai band (dan bug band difficulty tertangkap test), extension
   komposisi hanya dengan pasangan kuat, fail-closed tanpa sampel, dedup
   + cap open, prioritas `next()` + `recordOutcome` + event, persist
   roundtrip + korup, cap FIFO, `proposeFrom` dengan bandit nyata dari
   engine (skill gagal berulang → recover dengan nama dari registry).

Agent kini punya guru untuk dirinya sendiri: setiap kali metrik menunjukkan
frontier bergerak, tugas latihan berikutnya otomatis menyesuaikan — persis
siklus belajar mandiri Voyager.

## 30. Fase F29 — Memori graf entitas (HippoRAG)

Masalah: retrieval memori saat ini (FTS/BM25, vektor, RAPTOR) bersifat
**leksikal/semantik lokal** — pertanyaan hanya menemukan fakta yang berbagi
kata (atau kemiripan embedding) dengan pertanyaan. Pertanyaan multi-hop
("di kota apa Alice bekerja?" saat fakta yang tersimpan adalah "Alice
bekerja di Acme" + "Acme berkantor di Paris") tidak dapat dijawab karena
tidak ada fakta yang berbagi kata "Alice" dan "Paris". HippoRAG
(arXiv 2405.14831) meniru jalur memori hippocampus: ekstrak entitas+relasi
menjadi graf, lalu gunakan **Personalized PageRank (PPR)** — propagasi mass
multi-hop yang alami.

1. **`EntityGraphMemory`** — ✅: `agent_memory/lib/src/entity_graph.dart`
   (diekspor dari barrel). Simpul = entitas; relasi = ko-okurensi dalam satu
   fakta, bobot = jumlah fakta bersama (diturunkan ulang saat query —
   tanpa penyimpanan relasi terpisah).
2. **Ekstraksi entitas deterministik tanpa LLM** — ✅: rangkaian token
   berkapital (multi-kata dijadikan satu entitas, mis. "PT Maju Jaya") +
   nama berkutip; stopword kecil EN/ID dikecualikan; tokenisasi huruf/angka.
   Fakta dengan kurang dari 2 entitas tidak diindeks (retrieval trivial itu
   tugas FTS/vektor — graf memang untuk multi-hop).
3. **Retrieval PPR** — ✅: seed = entitas yang namanya muncul sebagai
   rangkaian kata di query (case-insensitive, deterministik, urutan sorted);
   iterasi `next = (1-damping)*seed + damping*propagasi` (default damping
   0.85, 20 iterasi); fakta diranking **massa PPR agregat** entitasnya +
   jarak hop BFS minimum ke seed — fakta seed massanya > hop 1 > hop 2
   (diverifikasi test HG-2/HG-9).
4. **Fail-closed & integrasi bi-temporal** — ✅: query tanpa entitas cocok →
   kosong (tidak pernah menebak); pemanggil memutuskan fakta mana yang layak
   (mis. hanya `state == 'active'` dan `isActiveAt(now)` F25) — indeks
   tidak pernah membocorkan fakta inaktif; `removeFact` menghapus jejak
   fakta; cap `maxEntities` (2000) dengan eviksi deterministik.
5. **Persist** — ✅: atomik (tmp + rename) best-effort; file menyimpan satu
   arah (entitas → fakta) dan `_rebuildFactEntities()` merekonstruksi arah
   sebaliknya saat load (bug tidak-tetap-hidup-setelah-restart tertangkap
   test HG-5); korup → kosong tanpa melempar.
6. **Uji** — ✅: `agent_memory/test/entity_graph_test.dart` (HG-1..HG-9):
   ekstraksi deterministik, rantai multi-hop 2 langkah lengkap dengan
   urutan massa (seed > hop 1 > hop 2) dan hitungan hop, determinisme dua
   eksekusi identik, fail-closed tanpa entitas, persist roundtrip + korup,
   cap entitas, penyaringan fakta inaktif (F25), `removeFact`, penguatan
   bobot ko-okurensi berulang.

Pertanyaan yang tidak berbagi satu kata pun dengan fakta target kini tetap
terjawab — memori agent memperoleh jalur asosiatif ala hippocampus, tanpa
LLM, tanpa dependensi baru, dan tetap fail-closed.

## 31. Fase F30 — Meta Agent Search (ADAS)

Masalah: semua evolusi sejauh ini menyasar **unit kecil** — skill (F26/F27)
dan tugas latihan (F28). Belum ada mekanisme yang menemukan **varian agent
secara utuh** (prompt + tool + parameter loop) dan membuktikannya lebih baik
dari baseline dengan eksperimen. Meta Agent Search (ADAS, arXiv 2408.08435)
menunjukkan meta-agent dapat menemukan agen baru yang mengungguli baseline
manusia-rancang — di Tiko diwujudkan aman: "program agent" adalah **spesifikasi
deklaratif** yang dieksekusi host, bukan kode arbitrer yang di-eval.

1. **`AgentProgram`** — ✅: `tiko_runtime/lib/src/agent_program_search.dart`
   (part dari lib utama agar memakai `EvalTaskSpec` eval gate F7 — satu
   bahasa task emas). Field: system prompt, `toolFilter`, `maxIterations`,
   `maxToolCalls`, `maxTokensPerTask`, lineage `parentId`, `reason`
   (`baseline` | `mutated`), `note` strategi, metrik akumulatif (`runs`
   batch, `executions` task, `passes`, `tokensTotal`, `lastPassRate`;
   `meanPassRate = passes/executions` — bug pencampuran unit batch/task
   tertangkap test MS-5).
2. **`AgentProgramArchive`** — ✅: pola archive DGM (F26): id monotonik
   `p<n>` tanpa pemakaian ulang, cap FIFO `maxPrograms` (128), persist
   atomik best-effort, korup → kosong tanpa melempar, `updateMetrics` untuk
   metrik akumulatif.
3. **Mutasi deterministik tanpa LLM** — ✅: 5 strategi berputar dengan
   jendela bergeser per generasi (semua strategi tersentuh): `narrow_tools`
   (buang tool terakhir sorted), `widen_tools` (tambah dari `allTools`),
   `raise_iterations`, `lower_tokens` (×3/4), `prompt_guard` (tambah
   guardrail bukti). Strategi tak relevan (mis. narrow saat 1 tool, widen
   tanpa katalog) **dilewati dan digantikan** — diverifikasi test MS-6.
4. **Loop generasi** — ✅: `runGeneration()` — baseline di-seed dan
   **dievaluasi sekali** di generasi pertama (bukti pembanding); induk =
   juara arsip dengan bukti, fallback baseline; tiap varian dievaluasi
   via `ProgramTaskRunner` yang diinjeksi host (eksekusi nyata tetap milik
   host), aturan lulus identik eval gate F7 (`agentProgramTaskPassed`),
   error runner dihitung gagal task; event `agent_search.program_evaluated`
   + `agent_search.generation`.
5. **`champion()` fail-closed** — ✅: hanya program dengan `runs ≥
   minSamples` (default 3) dan `meanPassRate > baseline + minImprovement`
   (default 0); tie-break token rata-rata lebih hemat; tanpa bukti → null
   (tidak pernah merekomendasikan varian setara baseline — test MS-8).
6. **Uji** — ✅: `tiko_runtime/test/agent_program_search_test.dart`
   (MS-1..MS-10): arsip roundtrip+korup, id monotonik+FIFO, updateMetrics,
   tabel aturan penilaian, baseline dievaluasi + varian bermutu, mutasi
   deterministik+rotasi+skip, prompt_guard menambal kegagalan → juara,
   fail-closed tanpa bukti, persist antar restart, report.

Agent kini dapat menemukan konfigurasi dirinya yang lebih baik — bukti
empiris menggantikan intuisi, arsip menjaga setiap varian, dan rekomendasi
hanya keluar bila data mendukung.

## 33. Fase F31 — A/B skill trial (uji terpasang kandidat vs incumbent)

Melengkapi gerbang promosi skill: `SkillPromotionGate` kini menilai
kandidat secara **isolasi** (minGoldenRatio) tanpa pembanding incumbent —
kandidat yang lulus 0.9 tetap bisa lebih buruk dari incumbent 1.0. Fase
ini menambahkan uji A/B terpasang di atas evaluator golden terisolasi
yang sudah ada (`buildGoldenEvaluator`):

1. **Harness `AbSkillTrial`** (tiko_runtime) — kandidat = salinan skill
   incumbent dengan body baru (versi +1, status trial); kedua lengan
   dievaluasi pada tugas golden yang sama, interleaved (urutan lengan
   berselang per putaran, urutan tugas diacak deterministik
   `seed + putaran`); judging per tugas identik golden gate
   (passed/weight); error evaluator dihitung kegagalan run
   (never-raises); cap 64 tugas, repeats 1..5.
2. **Keputusan fail-closed** — `promote` HANYA bila rate tertimbang
   kandidat > incumbent + `minImprovement` (default 0.05) DAN sampel
   per lengan ≥ `minTasks` (default 3); `keep` bila kandidat lebih
   buruk/setara; `inconclusive` bila sampel kurang/tugas kosong.
   Laporan persist `data/ab_trials/<slug>.json` + event `skill.ab_trial`.
3. **Wiring runtime** — `TikoRuntime.runAbTrial({slug, candidateBody,
   tasks?, config?})` memakai file golden per slug
   (`test/golden/<slug>.yaml`, fallback `skills_smoke.yaml`); tool
   `ab_skill_trial` (risk medium, verdict-only — tool TIDAK mengubah
   skill; keputusan tetap di gerbang promosi/operator).
4. **Gate loop perbaikan otomatis** — `SelfLearningEngine.abGate`
   (opsional, dipasang runtime): sebelum kandidat perbaikan dipasang,
   uji A/B dijalankan; verdict `keep` → kandidat DITOLAK (fail-closed,
   skill lama tetap); tanpa file golden → gate tidak memblokir apa
   pun (perilaku lama utuh).
5. **Uji** — `tiko_runtime/test/ab_skill_trial_test.dart` (12): promote/
   keep/setara/inconclusive sampel kurang/tugas kosong, evaluator throw
   never-raises, cap + determinisme seed + interleave, report roundtrip
   + save/load + korup → null, event, tool verdict + fail-closed, gate
   'keep' menolak kandidat di loop perbaikan.

Dengan ini loop belajar-mandiri mendapat gerbang bukti terpasang:
perbaikan skill otomatis tidak lagi cukup "tidak merusak" — ia harus
terbukti lebih baik dari versi yang berjalan.
## 32. Roadmap mandiri 2026-12 — moderator chat + desain vektor

Peta 7 domain rekomendasi fitur mandiri (moderator chat, social media
specialist, marketing, manajemen perusahaan, otomasi, desain vektor/3D,
self-learning loop) dieksekusi bertahap di atas inventaris nyata (~230
tool, 20+ gateway, scheduler + `context_from`, deep_research, skills
lifecycle, tool_forge, A2A/MCP). Status jujur per domain:

1. **Moderator chat — implemented**: `ChatModerator` dua lapis
   (heuristik deterministik + classifier LLM opsional) di
   agent_gateway; wiring TelegramGateway sebelum filter allowlist
   (bug unreachable versi awal ditemukan dan diperbaiki); policy
   fail-closed; ledger JSONL append-only dengan `digest()` 24 jam
   (wiring business digest moderasi: implemented — lihat §34).
   Env agentd `TIKO_MOD_*` (docs/05 §3b). Test:
   `chat_moderation_test.dart` (8) + `telegram_moderation_e2e_test.dart`
   (3, mock Telegram loopback).
2. **Desain vektor — implemented**: `svg_design` (agent_tools,
   terdaftar di tiko_runtime) — logo/poster/chart bar|garis/diagram
   dari spec terstruktur, deterministik, teks di-escape XML, output
   `.svg` wajib di dalam workspace. Test: `svg_design_test.dart` (7).
3. **Social media specialist — sebagian, tanpa kode baru**: posting
   Telegram/Discord/Slack/WhatsApp sudah ada via `SendMessageTool`
   (messaging_tools.dart, env-based); pipeline konten = komposisi job
   scheduler + `context_from` (konfigurasi/docs, bukan kode). Posting
   X/Twitter **tidak dilakukan** (butuh OAuth 1.0a signing — risiko
   dan scope tidak sepadan saat ini).
4. **Marketing/manajemen perusahaan — fondasi ada**: `nl_to_sql`
   (R7-lanjutan) + `db_search` untuk analitik bisnis; `buildDailyDigest`
   untuk digest harian; `kanban`/`meeting_notes`/`checkins` untuk
   operasional. Tidak ada kode baru pada tahap ini.
5. **Self-learning loop (refleksi pasca-run + A/B skill) — implemented**:
   rantai penuh terverifikasi di source. Refleksi pasca-turn:
   `TikoRuntime._reflectOnTurn` (buffer per-sesi → `ReflectionEngine.reflect`
   saat `minTurnsForReflection` tercapai, persist `lessons.json`, event
   `reflection.lessons`) + `_learnOnTurn` (feed `SelfEvolutionEngine.recordTurn`
   + sintesis skill via `SelfLearningEngine.processTurn`, event
   `skill.synthesized`; kandidat berstatus draft). A/B gate:
   `AbSkillTrialGate` (`ab_skill_trial.dart`) dipasang `createRuntime` —
   kandidat diuji vs incumbent pada tugas golden (`goldenDir`:
   `<slug>.yaml` atau fallback `skills_smoke.yaml`); verdict `keep` →
   kandidat DITOLAK (fail-closed), tanpa golden file gate tidak memblokir.
   Eval gate F7 menjadi bahasa penilaian yang sama. Tanpa LLM, loop tetap
   jalan dengan reward deterministik.
6. **Mesh/3D — ditunda**: feasible sebagai text-format (OBJ/glTF
   subset) tapi belum menjadi prioritas.

## 34. Fase F32 — digest moderasi harian (business digest moderasi)

Melengkapi item §32.1: `buildDailyDigest()` (F5) kini menyertakan bagian
**Moderasi (24 jam)** bila ledger gateway Telegram ada di
`$dataDir/moderation_ledger.jsonl` — hitungan keputusan non-ok per label
(spam/toxic/warn) + daftar chat dengan auto-delete terbanyak (maks 3).
Parsing baris identik dengan `ModerationLedger` (baris korup dilompati,
entri >24 jam diabaikan); tanpa ledger → bagian dilewati (digest tetap
sama saat moderasi mati); kegagalan baca bersifat best-effort dan tidak
pernah menggagalkan digest. Tanpa dependensi baru antar-package
(tiko_runtime membaca file ledger, bukan mengimpor agent_gateway). Test:
`f5_scheduler_extended_test.dart` (+3 — tanpa ledger, ledger dengan
entri fresh/stale/korup → hitungan tepat).
