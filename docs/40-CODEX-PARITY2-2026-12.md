# 40 — Paritas Codex Lanjutan (Desember 2026)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Lanjutan docs/37: lima gap paritas Codex yang direkomendasikan pada putaran
perbandingan ulang (C1, C3, C7, C4, C2) diimplementasikan dan di-wiring penuh
tanpa dependensi baru.

Status: **Implemented** (kode + wiring + test kontrak).

## C1 — `tiko run --output-schema <file>` (ala `codex exec --output-schema`)

- CLI `tiko run <prompt> --output-schema <file>`: flag dikeluarkan dari
  prompt; setelah turn selesai, jawaban divalidasi terhadap JSON Schema di
  `<file>`.
- Validator **schema_lite** (`packages/agent_tools/lib/src/schema_lite.dart`,
  diekspor dari `agent_tools.dart`): subset JSON Schema — `type`
  (string|number|integer|boolean|object|array|null), `required`,
  `properties` (rekursif), `items` (rekursif), `enum`, `minItems`,
  `maxItems`, `minLength`, `maxLength`. Keyword tak dikenal diabaikan
  (fail-open per kunci).
- Kegagalan parse JSON atau validasi → pesan di stderr + jawaban mentah +
  **exit code 3** (fail-closed; tidak di-emit sebagai sukses).
- Sukses → JSON ter-indent (mode `--json`) atau jawaban apa adanya.

## C3 — `tiko review [--base BRANCH] [--staged]` (ala `codex review`)

- Sumber diff: `--staged` → `git diff --staged`; `--base BRANCH` →
  `git diff <base>`; default → `git diff HEAD` (uncommitted).
- Diff di-cap 80.000 karakter dengan penanda pemotongan; statistik
  `git diff --stat` ikut dilampirkan.
- Prompt review terstruktur (bahasa Indonesia): temuan ber-severity
  (critical|high|medium|low|nit) dengan lokasi file:baris, anti-pujian
  (kode bersih → jawab `BERSIH`), dan baris verdict wajib
  `VERDICT: approve|request_changes`.
- Sesi `cli:review` (terpisah dari chat utama). Exit code **1** bila
  `request_changes`. Output JSON berisi `scope`, `review`, `verdict`.

## C7 — Preset config `presets.<nama>` + `--use-preset` (ala Codex profile)

- Section config baru:
  ```yaml
  presets:
    fast:
      provider: fast            # overlay providers.default_chat
    trusted:
      provider: local
      security_profile: trusted_workspace
  ```
- `TikoConfig.load(path, {String? preset})` → `TikoConfig.parse(text,
  {String? preset})`; overlay diterapkan **sebelum** validasi (provider
  wajib exists+enabled; security_profile wajib salah satu
  strict|standard|trusted_workspace).
- `TikoRuntime.create({String? preset})` meneruskan preset; CLI flag global
  `--use-preset NAMA` (sengaja terpisah dari `--preset` doctor toolchain dan
  `--profile` home profil M2).
- Preset tidak ditemukan → issue **non-fatal**, config dipakai apa adanya
  (fail-open yang aman).

## C4 — MCP lazy start (`mcp.lazy_start`)

- Config `mcp.lazy_start: true` (default false = start saat boot, perilaku
  lama): server MCP stdio di-start saat interaksi pertama (turn-granularity
  ala Codex), bukan saat boot — daemon idle tidak menahan child MCP.
- Hook di awal `chatWithStatus` (semua jalur: CLI, agentd, ACP, GUI,
  subagent) memanggil `toolOps.startMcp()` yang idempoten (`_mcpStarted`)
  dan **best-effort** — kegagalan start MCP tidak menggagalkan turn.
- Tools tetap terlihat di turn pertama karena start di-`await` sebelum
  routing tool.

## C2 — Sandbox network proxy (`sandbox.network_proxy`)

- Config:
  ```yaml
  sandbox:
    network_proxy: "http://proxy.local:3128"   # atau env:HTTP_PROXY
  ```
  Kosong (default) = perilaku lama `--network none`.
- Backend docker (non-persistent dan persistent): `--network bridge` +
  env `HTTP_PROXY`/`HTTPS_PROXY`/`NO_PROXY` **key-only** di argv; nilai
  di-inject ke environment proses docker CLI (pola envKeys yang sudah ada)
  sehingga secret tidak muncul di `ps`.
- Backend bubblewrap TETAP `--unshare-net` (proxy hanya berlaku untuk
  backend docker; didokumentasikan).
- Validasi config: prefix wajib `http://`, `https://`, atau `socks5://`;
  `env:REF` di-resolve via `resolveSecretRef` (tidak ter-set → issue
  non-fatal + proxy diabaikan).

## Wiring ringkas

| Titik | File | Perubahan |
| --- | --- | --- |
| C1 | `apps/tiko/bin/tiko.dart` | case `run`: flag `--output-schema`, validasi pasca-chat, exit 3 |
| C1 | `packages/agent_tools/lib/src/schema_lite.dart` | validator subset baru |
| C3 | `apps/tiko/bin/tiko.dart` | case `review` baru + usage |
| C7 | `packages/tiko_runtime/lib/src/tiko_config.dart` | preset overlay (provider + security_profile) |
| C7 | `packages/tiko_runtime/lib/src/tiko_runtime.dart` | `create({String? preset})` |
| C7 | `apps/tiko/lib/tiko_cli.dart` | `TikoArgs.usePreset` + flag `--use-preset` |
| C4 | `packages/tiko_runtime/lib/src/tiko_config.dart` | field `mcpLazyStart` |
| C4 | `packages/tiko_runtime/lib/src/tiko_runtime.dart` | hook `chatWithStatus` |
| C2 | `packages/agent_tools/lib/src/sandbox.dart` | `networkProxy` (persistent + non-persistent docker) |
| C2 | `packages/tiko_runtime/lib/src/tiko_config.dart` | field `sandboxNetworkProxy` |
| C2 | `packages/tiko_runtime/lib/src/tiko_runtime.dart` | wiring `SandboxRunner(networkProxy: ...)` |

## Test

- `packages/agent_tools/test/schema_lite_test.dart` — validator C1.
- `packages/agent_tools/test/sandbox_network_proxy_test.dart` — argv proxy C2.
- `packages/tiko_runtime/test/codex_parity2_config_test.dart` — preset
  (diterapkan / tidak ditemukan / load), `mcp.lazy_start`,
  `sandbox.network_proxy` (valid / invalid).
- `apps/tiko/test/tiko_cli_test.dart` — flag `--use-preset`.

## Yang sengaja belum (lanjutan)

- C8 (cloud handoff), C9 (SDK publik), C11 (voice WebRTC) — butuh keputusan
  infra/dependensi. C5/C6/C10 prioritas P3.
