# 26 — Rekomendasi Interop & Otomasi (R1–R5)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


> Tanggal: 2026-12 · Status: **diimplementasikan** (PR #308, merge `3e61f27`)
> Sumber: audit gap Tiko-Agent vs Claude Code / A2A / Hermes (docs/18, docs/19,
> docs/24). Setiap rekomendasi di bawah sudah punya jalur kode + test.

## Konteks

Audit mengidentifikasi lima fitur dengan paritas tertinggi terhadap agen
pembanding (Claude Code Pre/PostToolUse hooks, A2A protocol, plan-execute
orchestration, skill permission management, config schema migrations).
Semuanya dirancang fail-closed, opt-in, dan konsisten dengan konvensi
keamanan repo (docs/12 fase-12, docs/19 §3.1).

## §1 — A2A interop (R2)

**Referensi eksternal**: Google A2A (Agent2Agent) protocol — agent card di
`/.well-known/agent-card.json`, JSON-RPC 2.0 `message/send` + `tasks/get`.

Implementasi (`packages/agent_gateway/lib/src/http_api.dart`):

- `GET /.well-known/agent-card.json` — Agent Card (nama via
  `HttpApiServer(a2aAgentName: …)`, capabilities `streaming: true`,
  security bearer).
- `POST /v1/a2a` — JSON-RPC 2.0: `message/send` (jalankan turn via
  `onMessage`, session `a2a:<contextId>`), `message/stream` (SSE
  `text/event-stream` + `cache-control: no-cache`; urutan event
  task `submitted` → status-update `working` (`final: false`) →
  `artifact-update` + status-update `completed`/`failed`
  (`final: true`)), `tasks/get` (task in-memory,
  FIFO cap 128), error `-32700/-32600/-32601/-32602/-32001`. Validasi
  params bersama lewat `_a2aValidateMessage`; error `-32602` dikirim
  sebagai JSON biasa sebelum header SSE dibuka.
- Perbaikan `_isStatic` agar `/.well-known/` tidak ditelan handler file
  statis (root cause bug 404 pertama).

Test: `packages/agent_gateway/test/http_api_a2a_test.dart` (termasuk
urutan SSE streaming dan task tersimpan via `tasks/get`).

## §2 — (reserved) integrasi channel tambahan

Slot untuk rekomendasi interop channel berikutnya; belum diimplementasikan.

## §3 — Plan-execute runtime (R1)

**Referensi eksternal**: plan-and-execute orchestration (LangGraph
Plan-and-Execute; Voyager/plan-act loop). Menutup
`PlanExecuteOrchestrator` (packages/agent_core `orchestrator.dart`,
doc P1.2) yang sebelumnya eksperimen/khusus-pustaka.

Implementasi:

- Perintah `/plan-execute <tujuan>` pra-kunci di `chatWithStatus`
  (pola `/btw`) — opt-in `agent.plan_execute` (default false,
  fail-closed). Nonaktif → diperlakukan chat biasa.
- Plan diminta dengan format terikat `N. langkah :: kriteria` dan
  diparse ketat (`parsePlanExecuteSteps`, maks 6 langkah); jawaban
  tanpa langkah valid → gagal sebelum eksekusi.
- Setiap langkah = turn chat per-sesi terisolasi `<sesi>/plan/<i>`
  (gate kebijakan/approval produksi penuh); retry sekali dengan
  konteks kegagalan; gagal lagi → skipped + dilaporkan.
- Verifikasi akhir (`buildPlanExecuteVerifyPrompt`) + laporan markdown
  jujur (`buildPlanExecuteReport`).
- Event: `plan_execute.started/step/finished`.

File: `packages/tiko_runtime/lib/src/plan_execute_runtime.dart`
(helper murni) + handler di `tiko_runtime.dart`.
Test: `packages/tiko_runtime/test/plan_execute_runtime_test.dart`.

## §4 — Tool hooks (R3)

**Referensi eksternal**: Claude Code hooks — `PreToolUse` (matcher +
exit 2 = deny) dan `PostToolUse` (observasional).

Implementasi:

- Config `tool_hooks:` (daftar mapping `phase`/`tool`/`script`/
  `timeout_sec`/`env`) — parser `TikoConfig._parseToolHooks`
  fail-closed (aturan invalid dilompati dengan issue eksplisit).
- `HookedToolExecutor` (`packages/tiko_runtime/lib/src/tool_hooks.dart`)
  membungkus executor produksi di bootstrap + `chatWithStatus`.
  Golden evaluator terisolasi (`buildGoldenEvaluator`) sengaja TIDAK
  dibungkus agar metrik eval tetap deterministik.
- Fase `pre`: script `sh <script>` env minimal (`TIKO_TOOL`,
  `TIKO_TOOL_ARGS_JSON`, `TIKO_HOOK_PHASE`); exit 2 = tolak tool call;
  error lain fail-open + event `tool.hook_error`.
- Fase `post`: tambah `TIKO_TOOL_OK`, `TIKO_TOOL_DURATION_MS`; isi hasil
  tool tidak pernah diekspos ke script.
- Event EventBus `tool.pre_use`/`tool.post_use` hanya memuat nama tool +
  kunci argumen (bukan nilai) — anti-kebocoran secret; aturan `hooks:`
  webhook yang sudah ada dapat mengobservasi.

Test: `packages/tiko_runtime/test/tool_hooks_test.dart`.

Lanjutan (GUI-PH): CRUD live aturan tool hook lewat REST
`GET/POST/PATCH/DELETE /v1/tool-hooks*` (`TikoRuntime.toolHookAddRule/
toolHookUpdateRule/toolHookRemoveRule`, persist ke `tool_hooks:` via
`ConfigStore.replaceKey`, event `tool_hook.updated`) dan halaman GUI
**Tool hooks** (apps/agent_flutter `tool_hooks_view.dart`, route
`AppRoute.toolHooks`) — tanpa restart daemon.

Test tambahan: `packages/agent_gateway/test/http_api_tool_hooks_test.dart`
(501/400/CRUD/401) + `apps/agent_flutter/test/tool_hooks_repository_test.dart`
dan `tool_hooks_view_test.dart`.

## §5 — Skill permissions (R4)

**Referensi eksternal**: Claude Code skill allowlist per skill; agentskills
spec (frontmatter `tools:`).

Implementasi:

- `POST /v1/skills/<slug>/tools` (`SkillApi.updateSkillTools`):
  body `tools` (list string, dedup, maks 64); skill tidak ada → error.
- Persist atomik (tmp + rename) ke frontmatter `tools:` SKILL.md bila
  skill punya path; skill in-memory hanya berlaku live.
- Event `skill.tools_updated`.
- GUI (apps/agent_flutter `skills_view.dart`): detail sheet menampilkan
  chips izin tools + dialog edit (daftar dipisah koma).

Test: `apps/agentd/test/skill_feedback_api_test.dart` (kasus /tools).

## §6 — Config migrations (R5)

**Referensi eksternal**: config schema versioning ala Kubernetes API
machinery / database migrations — versi eksplisit, migrasi berurutan,
tolak versi lebih baru (fail-closed, tidak pernah menebak).

Implementasi (`packages/tiko_runtime/lib/src/config_migrations.dart`):

- `configSchemaVersion = 1`; config tanpa `schema_version:` = versi 0.
- `migrateConfigYaml` menerapkan langkah v(n-1)→v(n) berurutan;
  config `schema_version` > runtime → null → `TikoConfig.load`
  mengembalikan issue fatal (ditolak, bukan ditebak).
- `migrateConfigFile` menulis ulang file atomik (tmp + rename) sebelum
  parse — semua loader (runtime, ConfigStore, GUI) melihat skema terkini;
  issue non-fatal `migrasi skema diterapkan: v<n>` tercatat.
- Menambah migrasi baru: naikkan `configSchemaVersion`, tambahkan step
  murni di `_steps` (deterministik, idempoten).

Test: `packages/tiko_runtime/test/config_migrations_test.dart`.

## Catatan perbaikan lanjutan (post-implementasi)

- `ModerationLedger.digest` time-dependent (CI flaky, pre-existing di
  HEAD): clock kini dapat di-inject; default perilaku produksi tetap
  `DateTime.now` (fix `d282581`).

## §7 — Paritas Claude Code (P1–P6)

Hasil analisis perbandingan Tiko Agent vs Claude Code (CLI 2026): enam gap
prioritas. Status implementasi per bagian ini (branch paritas, Des 2026):

| # | Fitur | Status | Artefak utama |
|---|-------|--------|---------------|
| P1 | Hook diperluas: handler `prompt` + `mcp_tool` (selain webhook/script) | ✅ selesai | `HookRuleConfig.prompt/mcpTool/args` (`tiko_config.dart`), `HookExecutor.toolRunner` + `drainPromptBlock` (`event_hooks.dart`), injeksi blok `[HOOK PROMPT]` via `RuntimeContext.hookPromptBlock` |
| P2 | Plan mode interaktif — approve/reject per rencana oleh user | ✅ selesai | `PlanGateStore` + tool `plan_submit/plan_status/plan_execute` (`agent_tools/plan_gate.dart`), HTTP API `/v1/plans` (`agent_gateway/http_api.dart`), wiring `agentd.dart` |
| P3 | Metadata skill: `context: fork`, `preload`, `disable_model_invocation` | ✅ selesai | `Skill` (`agent_core/skills.dart`), preload berantai di `spawn_subagent` arg `skills` (`agent_tools/subagent.dart`) |
| P4 | Cross-session messaging dua arah | ✅ selesai | `SessionMessageBus` + tool `send_session_message` (`agent_tools/session_messages.dart`), blok `[PESAN ANTAR-SESI]` via `RuntimeContext.inboxBlock` |
| P5 | SDK publik (Python/TypeScript) | ⏸ menunggu keputusan bahasa & distribusi | — |
| P6 | Dynamic workflow DAG + GitHub Action headless | ✅ selesai | tool `workflow_run` (`agent_tools/workflow_run.dart`), workflow `.github/workflows/tiko-agent.yml` |

Kontrak keamanan lintas fitur (fail-closed):

- **P2**: satu-satunya jalur approve/reject adalah permukaan user
  (`/v1/plans/{id}/approve|reject`, GUI, CLI) — tidak diekspos sebagai tool
  agent; `plan_execute` menolak rencana `awaiting_approval`/`rejected` dan
  rencana milik sesi lain.
- **P1**: handler `mcp_tool` tanpa `toolRunner` host tercatat sebagai error
  hook (`hook.executed` outcome=error), bukan keheningan; antrian prompt
  per sesi dibatasi 10 entri (paling lama dibuang).
- **P4**: sesi tidak bisa mengirim pesan ke dirinya sendiri (anti-loop);
  pesan di-clamp 2000 char; antrian per sesi dibatasi 20 (drop-oldest);
  drain atomik — pesan tidak pernah dobel.
- **P6**: DAG divalidasi ketat sebelum eksekusi (nama unik, dependensi
  eksis, tanpa siklus — deteksi Kahn); langkah dengan dependensi gagal
  di-skip, bukan dieksekusi separuh.

Test: `plan_gate_test.dart`, `workflow_run_test.dart`,
`subagent_skill_preload_test.dart` (agent_tools), `skills_metadata_test.dart`
(agent_core), `hook_prompt_queue_test.dart` (tiko_runtime).
