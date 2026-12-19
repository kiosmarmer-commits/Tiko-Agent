# 37 — Paritas Codex (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Status: **Implemented** untuk F1, F3, F4, F5. F2 (model discovery) sudah ada
sejak docs/26: `ModelDiscovery` (`agent_providers/model_discovery.dart`),
`discover_models: true` per provider, method runtime `discoverModels`, dan CLI
(`apps/tiko/bin/tiko.dart`). Dokumen ini mencatat implementasi gap yang
teridentifikasi saat perbandingan Tiko vs OpenAI Codex.

## 1. F1 — Lifecycle hook deny/rewrite (paritas Claude Code)

### 1.1 Kontrak stdout JSON tool hook (PreToolUse)

Aturan `tool_hooks:` fase `pre` kini mendukung kontrak stdout JSON selain
legacy exit-code:

- `{"decision": "deny" | "block", "reason": "..."}` → tool call DITOLAK,
  pesan error tool memuat alasan.
- `{"decision": "allow" | "approve"}` → izinkan eksplisit (menimpa exit
  code non-2; exit 0 tanpa JSON tetap berarti lanjut).
- stdout bukan JSON / `decision` tidak dikenal → perilaku legacy: exit 2
  menolak, selain itu fail-open (error diobservasi `tool.hook_error`).

Env script tetap minimal: `TIKO_TOOL`, `TIKO_TOOL_ARGS_JSON`,
`TIKO_HOOK_PHASE` (+ `TIKO_TOOL_OK`/`TIKO_TOOL_DURATION_MS` fase post).
Implementasi: `tool_hooks.dart` (`parseHookDecision`, `HookDecision`).

### 1.2 Gate lifecycle prompt (`user_prompt_submit`, `session_start`)

API baru `HookExecutor.runGate(event, data)` menjalankan aturan `hooks:`
bertipe script yang cocok secara **sinkron** dan mem-parse stdout:

- `{"decision":"block","reason":...}` → aksi ditolak.
- `hookSpecificOutput.additionalContext` / `additional_context` /
  stdout plain non-kosong (clamp 4000 char) → konteks tambahan.

Wiring runtime (`tiko_runtime.dart`):

- `user_prompt_submit` — tiap turn non-internal, data `{session, prompt}`.
  Blocked → turn ditolak dengan pesan alasan + event `user_prompt.blocked`.
  Konteks tambahan digabung ke blok `[HOOK PROMPT]` turn yang sama
  (`hookPromptBlock`).
- `session_start` — turn pertama sesi non-internal (pelacakan
  `_sessionStartSeen`), data `{session}`.

Fail-open: script gagal (exit non-0, timeout, hilang) TIDAK pernah menolak —
tercatat di stat `gate[<event>]:<index>` + event `hook.gate_error`.
Aturan tanpa target script (webhook/prompt/mcp_tool) dilewati gate.

### 1.3 Pre-compact

Event `context.pre_compact` `{session, messages}` di-emit sebelum pipeline
kompaksi manual (`/compact`, `POST /v1/sessions/<id>/compact`) — pasangan
`context.compacted` yang sudah ada sebagai post. Aturan `hooks:` dapat
mengobservasinya seperti event lain (fire-and-forget).

## 2. F3 — Manifest environment (`tiko.env.yaml`)

File OPSIONAL `tiko.env.yaml` di root workspace mendeklarasi syarat
lingkungan; `tiko doctor` memvalidasi (check `env_manifest`, warn bila ada
yang belum terpenuhi, ok bila file absen/kosong):

```yaml
binaries: [git, node, python3]        # dicari di PATH (portable, tanpa which)
env: [GITHUB_TOKEN, OPENAI_API_KEY]   # wajib terisi non-kosong
files: [.env, skills/]                # relatif workspace; path escape ditolak
```

Fail-open: YAML invalid → doctor warn dengan alasan, runtime tetap jalan.
Implementasi: `env_manifest.dart` (`EnvManifest`, `EnvManifestCheck`,
`EnvManifestLoad`) — `verify({environment})` + `verifyFiles({workspace})`
dapat disuntik untuk test.

## 3. F4 — Plugin bundle manifest

Direktori `<workspace>/.tiko/plugins/<nama>/` berisi `.tiko-plugin.yaml`
(parser: `PluginBundle` di agent_core, `plugin_bundle.dart`):

```yaml
name: research-pack      # wajib
version: 1.2.0
skills:
  - skills/deep-research # path dir relatif dalam bundle
hooks:
  - event: session.titled
    script: hooks/notify.sh
mcp:
  - id: bundle-files
    type: stdio
    command: ./server.sh
    allow: ["*"]
```

Wiring runtime saat startup:

- **Skill** — subdirektori `skills:` dimuat via
  `SkillRegistry.loadFromDirectory` (path divalidasi tetap di dalam bundle).
- **Hook** — entri divalidasi `HookRuleConfig.validateJson` (kontrak sama
  dengan `hooks:` config, termasuk anti path-escape) lalu digabung ke
  `HookExecutor` (termasuk gate F1). Entri invalid → dilewati + event
  `plugin_bundle.hook_invalid`.
- **MCP** — referensi digabung ke `startMcp()` (dedup by id; config menang).
  MCP child process tetap baru jalan setelah daemon memegang instance lock.

Fail-open per bundle: manifest tidak ada → dilewati; YAML invalid/field
wajib hilang → event `plugin_bundle.error`, startup lanjut.

## 4. F5 — Fork sesi ↔ worktree

`TikoRuntime.forkSession(sessionId, {newId, withWorktree, baseBranch})`:

1. Duplikasi sesi (paritas `POST /v1/sessions/<id>/duplicate`).
2. Bila `withWorktree` (argumen) atau config `agent.session_fork_worktree:
   true` (default OFF) → buat worktree git `fork-<ts>` via
   `WorktreeManager` (branch `tiko/fork-<ts>`) dan simpan pemetaan
   sesi→worktree di `<dataDir>/session_worktrees.json`.
3. Event `session.forked` `{source, session, worktree?, worktree_error?}`.

Kegagalan worktree TIDAK menggagalkan fork (best-effort; error diamati di
event). `agentd` kini memakai `forkSession` untuk endpoint duplicate —
perilaku lama (duplikasi murni sesi) dipertahankan bila config OFF.

## 5. Yang sengaja TIDAK diimplementasi (jujur)

- **Cloud sandboxes Codex** (worker cloud terkelola per task): Tiko sudah
  punya sandbox Docker/bubblewrap/cloud (Modal/Daytona) — duplikasi tidak
  memberi nilai tambah.
- **Voice interface Codex**: Tiko punya `voice_binding.dart`; UI suara penuh
  butuh keputusan produk, bukan gap teknis.
- **Agent-native CI reporting Codex**: sudah ada via GitHub Action
  `tiko-agent.yml` (docs/26 P6) dan `webhooks.outbound`.

## 6. Verifikasi

- `packages/agent_core/test/plugin_bundle_test.dart` (5).
- `packages/tiko_runtime/test/lifecycle_gate_test.dart` (10): runGate
  plain/block/spec/fail-open/skip, HookedToolExecutor deny/allow JSON,
  parseHookDecision + parseGateOutput.
- `packages/tiko_runtime/test/plugin_bundle_hooks_test.dart` (4).
- `packages/tiko_runtime/test/env_manifest_test.dart` (6).
- `packages/tiko_runtime/test/fork_worktree_test.dart` (3, butuh `git`).
- `packages/tiko_runtime/test/runtime_doctor_test.dart` (+2 env_manifest).
