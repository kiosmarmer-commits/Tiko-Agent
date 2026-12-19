# 23 — Audit Source Map (2026-11-30)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


> **Jenis dokumen:** Snapshot audit tertanggal. Menganalisis source terhadap commit HEAD pada tanggal di atas dan memetakan setiap package/modul/fungsi/algoritma utama, lalu membandingkannya dengan dokumentasi. Menurut konvensi repo, dokumen historical boleh dipertahankan sebagai arsip, tetapi tidak boleh menjadi rujukan status HEAD tanpa label tanggal — gunakan [00-INDEX.md](00-INDEX.md) sebagai rujukan status terkini.

**Tanggal audit:** 30 November 2026
**Basis:** HEAD `main` (audit dilakukan di PR #251, branch `vibe/r6-lite-codegraph-docs-1acb96`)
**Metode:** enumerasi seluruh file `lib/src/` per package, grep nama tool (`name: '...'`), endpoint REST (`http_api.dart`), tipe provider (`provider_factory.dart`), command CLI (`apps/tiko/bin/tiko.dart`), lalu dibandingkan dengan docs/01–docs/14.

## 1. Ringkasan

- **Kesimpulan utama:** Tidak ada TODO/FIXME/`UnimplementedError` yang tertinggal di source. Fungsionalitas yang belum ada (R5, AST tree-sitter, NL-to-SQL, dll.) memang tidak ada stub-nya — ketidakhadirannya jujur.
- **Drift terbesar ada di dokumentasi, bukan kode:** sebagian besar docs menulis status snapshot lama (mis. docs/02 mencatat 5 tipe provider padahal `provider_factory.dart` punya 34 case).
- Semua divergensi yang ditemukan diperbaiki di PR ini; daftarnya di §4. Gap yang tersisa (belum diimplementasikan, bukan drift) di §5.

## 2. Peta package → modul utama

Total sekitar ~192k LOC Dart. Angka LOC adalah perkiraan audit (bukan kontrak).

### 2.1 `packages/agent_core` (~83 file, ~20k LOC)

Loop agent dan logika percakapan inti.

| Modul | Isi/algoritma |
|---|---|
| `agent_loop.dart` | Loop turn utama: panggil provider, eksekusi tool call, iterasi sampai selesai/budget. |
| `compactor.dart`, `compaction_events.dart`, `compaction_display.dart`, `idle_compaction.dart` (runtime) | Kompaksi konteks saat jendela penuh + kompaksi idle. |
| `context_builder.dart`, `context_expander.dart`, `context_files.dart`, `context_breakdown.dart` | Perakitan system prompt dari memory/fakta/berkas; expander @referensi; breakdown ukuran konteks. |
| `budget_guard.dart`, `iteration_budget.dart`, `credits_tracker.dart`, `account_usage.dart` | Batas biaya/iterasi per turn dan per akun. |
| `loop_detector.dart`, `edit_loop_guard.dart`, `empty_response_guard.dart`, `error_classifier.dart` | Deteksi loop tool berulang, guard edit berulang, guard respons kosong, klasifikasi error untuk retry. |
| `feedback.dart`, `learn.dart`, `evidence_ledger.dart` | Loop feedback 👍/👎 dan self-learning (LEARN-01, docs/06). |
| `agent_team.dart`, `bot_mode.dart`, `bot_mode_gate.dart` | Tim agent, mode bot, gate mode. |
| `genui.dart`, `genui_actions.dart`, `agent_a2ui.dart` | Generative UI + protokol A2UI (docs/14). |
| `eval_harness.dart`, `golden.dart`, `api_bank_eval.dart`, `memory_rank_eval.dart` | Harness evaluasi, golden test, eval ranking memory. |
| `checkpoints.dart`, `cancellation.dart`, `lease.dart`, `isolate_pool.dart` | Checkpoint turn, pembatalan, lease lintas proses, pool isolate. |
| `fast_mode.dart`, `markdown_tables.dart` | Mode cepat dan normalisasi tabel markdown. |

### 2.2 `packages/agent_tools` (~105 file, ~39k LOC)

Katalog tool terbesar; ~puluhan tool terekspos ke model. Kelompok utama:

- **Berkas & kode:** `builtin.dart` (read/write/list), `patch_file.dart`, `grep.dart`, `git_tools.dart`, `code_context_tool.dart` (definition/refs/**graph** call-edge R6-lite), `code_search_tool.dart` (pencarian + chunking per-definisi R6-lite), `code_execution.dart` + `language_registry.dart` (~100 bahasa via `sh -c` jailed), `execute_code.dart` (registry per-bahasa), `archive_tool.dart`, `file_safety.dart`.
- **Browser & web:** `browser_tool.dart`, `cdp_browser.dart`, `browser_backends.dart`, `cloud_browser_tool.dart` (backend cloud `Browserbase`/`BrowserUse`/CDP via `CloudBrowserRouter`, terdaftar sebagai `cloud_browser`), `camofox_browser_tool.dart` + `lightpanda_browser_tool.dart` + `nous_portal_browser_tool.dart` (parity Hermes, ter-wiring via `external_tool_wiring.dart`), `firecrawl_anydoc_tool.dart`, `web_search.dart` + `specter_lite.dart`. Kelas duplikat superseded (`browser_cdp_tool`, `browserbase_tool`, `browseruse_tool`, `firecrawl_browser_tool`, `browser_vault_tool`, `browser_dialog_tool`) dihapus pada triase wiring 2026-12 — fungsinya sudah tercakup `browser` + `cloud_browser` + `firecrawl_anydoc`.
- **Data & knowledge:** `db_search_tool.dart`, `nl_to_sql_tool.dart` (opt-in `agent.nl_to_sql`, generator LLM di-inject runtime), `rag_ingest`/`rag_query` (`rag_tools.dart`), `deep_research`, `evidence_tools.dart`, `graph_query` (`graph_rag_tool.dart` di runtime), `log_search_tool.dart` (runtime), `error_memory.dart`.
- **Otonomi & self-learning:** `deep_solve`, `swe_fix`, `critic`, `tool_maker`, `tool_package`, `curriculum`, `sop`, `bot_team`, `group_chat`, `routine`, `skill_benchmark`, `review_learnings`, `meeting_notes`, `checkins`, `usage_report`, `authz` (skill/tool authz), `decision_log.dart`, `defer_question.dart`.
- **Perangkat & media:** `computer_use_tool.dart`, `smart_home` (jalan via agent_gateway), STT/TTS terwiring lewat `agent_gateway` (`tts.dart`, `stt.dart`, `voice_loop.dart` — file `audio_tools.dart` di agent_tools adalah duplikat mati dan telah dihapus pada audit wiring 2026-12), `termux` (ter-wiring ber-gating host Android via `external_tool_wiring.dart`), `image/video provider` (`deepinfra_*`, `comfyui_provider.dart`).
- **Observability & sesi (ter-wiring 2026-12):** `session_lens_tool.dart` (analisis trajectory JSONL), `traceverse_otel_tool.dart` (OTLP/HTTP JSON), `alibaba_observability_tool.dart` (SLS Web Tracking, env `TIKO_ALIBABA_SLS_*`), `hermes_cloud_tool.dart` (env `TIKO_HERMES_CLOUD_URL`+`HERMES_CLOUD_TOKEN`), `langfuse_tool.dart` + `hermes_telemetry_tool.dart` (ber-gating env, lihat `external_tool_wiring.dart`).
- **Infra tool:** `api_server.dart` (HTTP API server penuh, lihat §3), `a2a_tool.dart`, `acp_agent.dart`, `action_validate_tool.dart`, `guardrail_tool.dart`, `batch_processing.dart`, `direct_commands.dart`, `hermes_telemetry_tool.dart` (ter-wiring ber-gating env `TIKO_HERMES_TELEMETRY_KEY`), `mcp` (client stdio + HTTP; server stdio + Streamable HTTP `McpHttpServer` — implemented, lihat §5 item 2; catatan §2.2 lama "server transport HTTP belum ada" usang — diperbaiki; klien single-layanan `github_mcp`/`deepwiki_mcp`/`linear_mcp` dihapus — aksesnya lewat konfigurasi server MCP generik `mcp.servers`).
- **R6-lite (PR ini):** call-edge graph regex di `code_context_tool.dart` (pass-1 definisi, pass-2 region per definisi, batas `maxRegionLines=200`, `maxCalleesPerCaller=12`, `maxNames=5000`, `maxEdgesOut=500`) dan chunking per-definisi di `code_search_tool.dart` (region antar definisi, cap 160 baris, sub-window dengan overlap; fallback window bila tidak ada definisi).

### 2.3 `packages/tiko_runtime` (~80 file, ~34.5k LOC)

Orkestrasi runtime + integrasi tool + konfigurasi.

- `tiko_runtime.dart` (file inti, ribuan baris): wiring seluruh subsistem — memory store, layered memory, RAG pipeline + HyDE (R8), feedback loop (`applyTurnFeedback`, LEARN-01), ESTOP gate (`/pause`/`/resume`), tool registry, komaksi, event bus.
- `provider_factory.dart`: **34 tipe provider** (lihat docs/02 yang kini memuat tabel lengkap).
- **Keamanan:** `authorization_memory.dart` (TTL smart approval, Fase 39), `approval_ledger.dart`, `approval_rules.dart`, `capability.dart`, `estop.dart`, `cross_process_lock.dart`.
- **Otonomi:** `bot_team.dart`, `group_chat.dart` + `group_chat_wiring.dart`, `bot_group_router.dart`, `deep_solve.dart`, `code_loop.dart`, `curriculum.dart`, `final_claim_critic.dart`, `background_review.dart`, `idle_consolidation.dart`.
- **Data/knowledge:** `graph_rag_tool.dart`, `log_search_tool.dart`, `kanban_board.dart`, `doc_extract.dart`, `attachment_ingest.dart`, `attachments.dart`.
- **Eval & benchmark:** `benchmark_suite.dart`, `benchmark_replay.dart`, `eval_gate.dart`, `insights.dart`.
- **A2UI/UI:** `a2ui_bridge.dart`, `a2ui_research.dart`, `character_card.dart`, `context_file.dart`, `context_refs.dart`.
- **Infra:** `config_store.dart`, `daemon_manager.dart`, `event_bus.dart`, `event_hooks.dart`, `api_token_store.dart`, `cost_ledger.dart`, `activity_tracker.dart`.

### 2.4 `packages/agent_gateway` (~46 file, ~13k LOC)

- `http_api.dart`: **~75 pola endpoint REST** `/v1/*` + `/webhooks/*` (docs/05 §4 kini memuat tabel lengkap).
- **Channel gateway (20+):** telegram, discord (+voice), slack, whatsapp-family (`hsm_gateway.dart`), email/IMAP (`imap_client.dart`, fail-closed env), matrix, signal, line, feishu, dingtalk, wecom, qq, mattermost, ntfy, teams, sms, home_assistant, hermes_relay.
- **Suara:** `voice_loop.dart`, `stt.dart` (chain 10 provider), `tts.dart` + `tts_providers.dart`, `hotword.dart`, `subprocess_hotword.dart`.
- **Infra:** `rate_limiter.dart`, `resilient_gateway.dart`, `delivery_ledger.dart`, `progressive_stream.dart`, `webhook_endpoint.dart`, `webhook_signature.dart`, `nacl_secretbox.dart`, `skill_api.dart`, `smart_home.dart`, `text_split.dart`, `cli_gateway.dart`.

### 2.5 `packages/agent_providers` (~46 file, ~8k LOC)

- Adapter per tipe provider (docs/02 tabel lengkap 34 tipe): `openai_compat.dart`, `openai_responses.dart`, `anthropic_compat.dart`, `gemini_compat.dart`, `azure_openai.dart`, `bedrock_provider.dart`, `ollama_native.dart`, `ollama_embed.dart`, plus adapter cloud/preset (mistral, deepseek, openrouter, kimi, zai, alibaba, moa ensemble, dll.).
- **Resilience:** `circuit_breaker.dart`, `credential_pool.dart`, `fallback_manager` (security), `capability_probe.dart`, `model_discovery.dart`, `onboarding_probe.dart`, `oauth_device.dart`.
- **Optimasi:** `prompt_cache.dart`, `provider_presets.dart`, `bounded_error_body.dart`, `decision_llm_json.dart`, `decision_system_one.dart`.

### 2.6 `packages/agent_memory` (~28 file)

Backend SQLite/FTS5 + seluruh modul memori lanjutan. Rincian algoritme ada di docs/04 (kini mencakup §8 pipeline RAG, §9 memori berlapis, §10 modul lanjutan: HDC, RAPTOR-lite, ContextPager, SPECTER-lite, HyDE, adapter cloud RetainDB/ByteRover/Supermemory/Mem0/Honcho/Hindsight, `chunk_vector_cache`, `agent_migration`).

### 2.7 Package lain

| Package | Isi |
|---|---|
| `agent_security` | `permission_gate.dart`, `capability_gate.dart`, `shell_policy.dart`, `tirith.dart`, `prompt_guard.dart`, `secret_store.dart` (XChaCha20-Poly1305 + Argon2id), `credential_manager.dart`, `redactor.dart`, `sanitizer.dart`, `taint.dart`, `smuggling_scan.dart`, `kill_switch.dart`, `smart_approval.dart`, `token_anomaly.dart`, `injection_eval.dart`, `audit_log.dart`, `fallback_manager.dart` — rincian di docs/07. |
| `agent_calc` | `calc_engine.dart` + `calc_sandbox.dart`; submodul core/dates/eval/finance/parse/stats/units. |
| `agent_scheduler` | `scheduler.dart`, `cron.dart`, `job_store.dart`, `job_outputs.dart`, `timezones.dart`, `schedule_tool.dart`, `watch_probe.dart` — docs/05. |
| `prediksi` | 16 tool prediksi pasar: submodul backtest, core, cycles, ensemble, fundamental, konsensus, macro, ml, pola, regime, risiko, stats, technical. Output bersifat analisis, bukan jaminan hasil. |
| `simpul_core` | Vault graph (note_parser, graph_csr, quadtree, force/multi_level layout + cache, ivf_index, hybrid_search, rag, vault_crypto/auto_lock/recovery/delta_sync, ai_permissions). |
| `tiko_tui` | Slash commands + TUI (termasuk passthrough `/pause`/`/resume` ke ESTOP). |

### 2.8 Apps & editors

| Path | Isi |
|---|---|
| `apps/tiko` | CLI: `setup`, `doctor` (+`--probe`, `--fix`), `batch`, `eval`, `training`, `team`, `surface`, `mcp`, `settings`, `fix`, `route`, `code-index`, `skills`, `approvals`, `config`, `daemon`, `jobs`, dll. |
| `apps/agentd` | Daemon headless: gateway channels + scheduler + IMAP inbound (docs/05). |
| `apps/agent_flutter` | Klien dashboard Flutter (~35k LOC) — menerima surface dinamis A2UI. |
| `apps/simpul` | App vault/catatan berbasis `simpul_core`. |
| `apps/tiko_widgets` | Widget bersama untuk UI Flutter. |
| `editors/vscode-tiko` | Ekstensi VS Code. |

## 3. Inventaris kontrak eksternal

- **Provider (34 tipe):** mock, openai_compat, responses, azure, bedrock, ollama_native, llamacpp, anthropic (+alias anthropic_messages), gemini, mistral, minimax, openrouter, deepseek, fireworks, novita, nous_portal, xiaomi_mimo, kimi, ai_gateway, zai, arcee, gmi, nebius, kilocode, tokenhub, tokenplan, alibaba, opencode_zen, opencode_go, commandcode, actual, ramprouter, langchain_gateway, moa.
- **Tool:** ~130 nama tool terekspos (daftar kelompok di docs/03 §1; termasuk 16 tool `prediksi_*` dan ~100 nama bahasa di registry `execute_code`).
- **REST API:** ~75 pola endpoint (tabel lengkap di docs/05 §4).
- **CLI:** perintah di atas (§2.8); detail per-subcommand di `tiko <command> --help`.

## 4. Divergensi dokumentasi yang ditemukan (dan status perbaikan)

| Dokumen | Divergensi ditemukan | Status |
|---|---|---|
| docs/01 | Tabel workspace tidak memuat `prediksi`, `simpul_core`, `tiko_tui`, `apps/simpul`, `apps/tiko_widgets`, `editors/vscode-tiko`; diagram menulis "beberapa channel" padahal 20+ | ✅ Diperbaiki (PR #251) |
| docs/02 | Tabel adapter hanya 5 tipe vs 34 case di `provider_factory.dart` | ✅ Diperbaiki (PR #251) |
| docs/03 | Tabel tool kehilangan ~9 kelompok tool (riset, otonomi, prediksi, smart home, dll.); klaim feedback fire-and-forget sudah usang | ✅ Diperbaiki (PR #251) |
| docs/04 | Modul lanjutan (HDC, RAPTOR, ContextPager, SPECTER-lite, HyDE, adapter cloud, chunk cache, migration) tidak disebut sama sekali | ✅ Diperbaiki (PR #251, §10) |
| docs/05 | Tabel endpoint API kehilangan ~20 endpoint; klaim IMAP "belum dipasangkan" usang (sudah wired fail-closed) | ✅ Diperbaiki (PR #251) |
| docs/06 | Klaim "feedback 👍/👎 belum dipasang" usang — loop sudah end-to-end sejak LEARN-01 | ✅ Diperbaiki (PR #251) |
| docs/07 | Tidak menyebut `estop.dart`, `file_safety.dart`, `AuthorizationMemory` (Fase 39), `language_registry`, `computer_use` | ✅ Diperbaiki (PR #251, §10) |
| docs/14 | Baris GUI pages masih "⚠️ UI statik" padahal klien sudah menerima surface dinamis A2UI | ✅ Diperbaiki (PR #251) |
| PR_STATUS.md, CHANGES_SUMMARY.md | Ditulis sebagai status HEAD padahal isinya snapshot lama | ✅ Diberi label arsip (PR #251) |
| docs/22 | Baris R6 masih "belum" padahal R6-lite (regex call-edge + per-def chunking) sudah masuk | ✅ Diperbaiki (PR #251) |

## 5. Gap yang tersisa (belum diimplementasikan — jujur, bukan drift)

Urutan prioritas mengikuti docs/22 §3:

1. ~~**R5 — browser login sessions** (persistent login state untuk browser tool)~~ — **implemented**: env `TIKO_BROWSER_PROFILE_DIR` (atau param `CdpSession.profileDir`) menjadikan direktori itu `--user-data-dir` Chromium sehingga cookie/login bertahan antar-run; tanpa env perilaku lama (profil temp sekali pakai) tetap.
2. ~~**MCP Streamable HTTP server transport**~~ — **implemented**: `McpHttpServer` (`tiko mcp --http`) — POST JSON-RPC + header `Mcp-Session-Id` fail-closed (respons JSON atau SSE via Accept), notifikasi 202, DELETE terminate, GET stream SSE per sesi + keep-alive, bearer token opsional. Ditambah MCP hardening v2 (screening poisoning, anti rug-pull, structured output, lazy schema, elicitation, progress, prompts) — rujuk docs/03 §"MCP hardening v2".
   - ~~docs/03 bagian "Tiko sebagai MCP Server" masih bilang "stdio saja"~~ — diperbaiki (stdio + Streamable HTTP + section hardening v2).
3. **AST tree-sitter chunking** — kini AST-lite: batas region definisi sadar brace-depth (string/komentar dilucuti, baris kontrol ditolak, region seimbang) di `code_search_tool.dart` (docs/27). AST nyata per-bahasa — **pembaruan 2026-12-19 (docs/129): untuk Dart sudah full AST via `package:analyzer` (dependency baru di `agent_tools`); tree-sitter multi-bahasa menjadi fase 2**. Catatan "tanpa dependensi" di atas adalah arsip historis.
4. ~~**NL-to-SQL penuh**~~ — **implemented (opt-in)**: `agent.nl_to_sql` mengaktifkan generator SQL ber-LLM auxiliar (`nl_to_sql_tool.dart`, wiring `tiko_runtime.dart`) di atas `sql_guard` (validator statis read-only: satu statement SELECT/WITH, DML/DDL/pragma/attach ditolak, komentar blok ditolak, opsi `require_limit`) sebagai gerbang sebelum eksekusi. Klaim lama "masih belum" di item ini usang — diperbaiki 2026-12 (lihat docs/28).
5. ~~**R10b — ekstraksi metadata paper** (DOI/venue/bibtex)~~ — **implemented**: tool `paper_metadata` (regex deterministik: DOI, arXiv ID, tahun, kandidat venue, blok BibTeX, kandidat judul; heuristik jujur, bukan parser akademik penuh).
6. **MLX → GGUF auto-conversion** — llamacpp adapter mengharuskan model sudah GGUF.
7. **Verifikasi device accessibility** (Android/iOS) belum diuji end-to-end di CI.
8. ~~**P1.2 — wiring orchestrator multi-agent lintas perintah**~~ — **sebagian besar tertutup**: `PlanExecuteOrchestrator` kini ter-wire ke CLI via `tiko plan <tujuan> [--max-steps N]` (docs/28). Wiring di dalam agent loop tetap dihindari secara sadar: SessionLock tidak re-entrant (lihat catatan EXPERIMENTAL di `agent_core/src/orchestrator.dart`).

Item di atas adalah pekerjaan implementasi, bukan ketidaksesuaian dokumen; jangan menambahkannya ke docs sebagai "selesai" sebelum benar-benar ada.

## 5b. Gap audit eksternal 2026-12 yang ditutup (update PR interop)

Hasil audit "apa yang kurang vs lanskap eksternal 2026" (pembanding: A2A v1.0, MCP Registry resmi, OpenAI Agents SDK/Claude Agent SDK, OTel GenAI semconv):

1. ~~**Integrasi MCP Registry**~~ — **implemented (read-only + preview config)**: `McpRegistryClient` + tool `mcp_registry_search` — pencarian/detail server di registry resmi (registry.modelcontextprotocol.io), hanya https, redirect ditolak, respons dibatasi 1 MiB. Tool `mcp_registry_preview` melengkapi: menghasilkan snippet YAML `mcp.servers` siap-tempel (paket npm → `npx -y pkg@ver`, pypi → `uvx pkg`, remote https → `type: http`) dengan id tersanitasi `[a-z][a-z0-9_-]{0,31}`, `allow` wajib non-empty, `risk` medium/high. Tiko TIDAK menulis config otomatis — operator review & pasang manual (fail-closed, tanpa auto-install).
2. ~~**A2A v1.0 incoming + discovery**~~ — **implemented**: `A2aHttpServer` (`tiko a2a [--port] [--host] [--token]`) — Agent Card `/.well-known/agent-card.json`, JSON-RPC `message/send` (delegasi task non-streaming → satu turn Tiko, sesi `a2a:*`), `message/stream` (SSE; wajib header `Accept: text/event-stream`; event submitted → working → artifact-update → completed/failed; granularitas kasar satu turn, bukan token streaming), `tasks/get`, push notifications (params `configuration.pushNotification` / fallback `metadata.pushNotificationConfig`, bentuk `{url, token?}`; POST JSON `{taskId, state, text}` best-effort SSRF-guarded, timeout 10s, status push dicatat di task — tidak pernah menggagalkan hasil), bearer token opsional, bind loopback default. Tool `a2a_agent_card` (klien discovery, SSRF-guarded) melengkapi `a2a_send_task` yang kini punya params opsional `push_url`/`push_token` (SSRF-checked).
3. ~~**Subagent latar belakang**~~ — **implemented**: `subagent_bg` (spawn tanpa memblokir turn, budget/izin diwarisi P1-09) + `subagent_collect` (status/hasil, wait 0-60s); store in-memory cap 32 task.
4. ~~**OTel GenAI semantic conventions**~~ — **implemented**: span `invoke_agent` (turn) + `execute_tool` per tool call, atribut `gen_ai.*` (operation, agent name, model, usage tokens, tool name/error/duration) ditambahkan di samping key `tiko.*` historis; export tetap OTLP/HTTP opt-in dengan privacy allow-list.
5. ~~**Sandbox eksekusi eksternal**~~ — **implemented (opt-in)**: tool `run_code_remote` — kode dijalankan di sandbox VM milik operator via env `TIKO_REMOTE_SANDBOX_URL` (+ `TIKO_REMOTE_SANDBOX_TOKEN`); tanpa env tool menolak fail-closed (tanpa fallback lokal); https wajib (http hanya loopback), redirect ditolak, output cap 1 MiB.
6. **Voice breadth (katalog Hermes belum di-wire ke runtime), memori cloud first-class, MLX→GGUF** — masih terbuka (butuh provider/credentials/tooling eksternal; tidak bisa ditutup additive tanpa dependensi baru). Catatan: `context_from` chaining sudah **implemented sejak PR #164** (JobStore.contextFrom + JobOutputStore + injeksi prompt di runtime, fail-soft; test `f5_scheduler_extended_test.dart`, `f5_context_watch_test.dart`) — tidak lagi terbuka. Voice generik OpenAI-compatible secara capability sudah ada (`OpenAiTtsProvider` menerima baseUrl arbitrer; STT local whisper/local_command + 8 hosted provider; TTS local CLI piper/edge-tts/custom). **Fase 55 — ter-wire ke config runtime**: katalog `TtsProviderFactory` kini bisa diikat dari config section `voice:` (`tts_provider`, `tts_base_url`, `tts_api_key` env-only `env:VAR`, `default_voice`, `default_model`, `command_template`) — `VoiceBinding.resolve` fail-closed (provider kosong/unknown tanpa template → null) diekspos via `TikoRuntime.voiceProvider` (`voice_binding.dart`); test voice_binding_test.dart. Yang masih terbuka: pipeline end-to-end per-channel — **untuk Telegram kini tertutup** (docs/86: balasan suara outbound `sendAudio` via knob `voice.reply_voice` default off + fallback teks fail-open; inbound STT sudah ada sejak sebelumnya); channel lain (WhatsApp/Discord/dll.) tetap terbuka. MLX→GGUF butuh macOS + `mlx_lm` (sandbox audit Linux) — tidak feasible dites tanpa tooling eksternal.

## 6. Batasan audit

- Audit dilakukan statis (pembacaan source + grep), tanpa `dart analyze`/`dart test` lokal (Dart SDK tidak tersedia di lingkungan audit); verifikasi eksekusi bergantung CI PR #251.
- Pemetaan §2 mencakup modul utama per package, bukan setiap fungsi privat; kontrak yang dijanjikan ke user (tool/API/CLI/provider) diinventarisasi penuh di §3.
- Angka LOC dan jumlah endpoint/tool adalah snapshot tanggal ini dan akan bergeser.
