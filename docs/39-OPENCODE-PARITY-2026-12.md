# 39 — Paritas OpenCode: LSP, Formatter, Todo, Discovery (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Status: **Implemented** untuk G1–G3; G4 **Implemented** (responder + CLI),
distribusi via `scripts/install.sh`.

Pembanding: [OpenCode](https://github.com/sst/opencode) (SST/Anomaly) —
agent coding client-server dengan LSP 30+ server, formatter engine, todo
tool, dan discovery mDNS. Laporan analisis lengkap ada di percakapan
putaran 59; dokumen ini mendokumentasikan implementasi G1–G4 di Tiko.

## G1 — LSP client + diagnostics loop (P1)

OpenCode memakai LSP untuk diagnostics loop pasca-edit. Tiko sebelumnya
hanya punya `verify_project` (build penuh — berat). Sekarang:

- **`LspManager`** (`packages/agent_tools/lib/src/code_intelligence.dart`) —
  client JSON-RPC 2.0 over stdio dengan framing `Content-Length`
  (`StdioLspChannel`), handshake `initialize`/`initialized`, `didOpen`/
  `didChange` ber-versioning, `diagnostics(uri, {text})` menunggu
  `textDocument/publishDiagnostics`, `hover`, dan `close` (shutdown + kill).
- **Config operator** — section `lsp:` per server (ala OpenCode
  `lsp.<name>.command`), argv **tanpa shell**:
  ```yaml
  lsp:
    dart:
      command: [dart, language-server, --lsp]
      extensions: [.dart]
  ```
- **Tool `lsp`** (action `diagnostics|hover|servers`) — fail-closed: binary
  tidak ada → pesan jujur ke model, bukan error samar.
- **Hook pasca-edit** — setiap `write_file`/`patch_file` sukses otomatis
  memicu diagnostics (maks 10 dilaporkan ke model).
- Default **off** (tanpa config `lsp:` tidak ada spawn, tidak ada tool).

## G2 — Formatter engine (P2)

- **`FormatterEngine`** — rule argv per ekstensi dengan placeholder `{file}`
  wajib; dijalankan tanpa shell, timeout 30 s, **fail-open** (gagal hanya
  dilaporkan, edit tetap sukses):
  ```yaml
  formatter:
    .dart: [dart, format, {file}]
  ```
- Digabung dengan G1 pada satu hook pasca-edit: format dulu, lalu diagnostics
  dari isi terbaru.

## G3 — Todo tool per-sesi (P2)

- **`TodoStore`** — state per `session.id`, kontrak **write-replaces** ala
  `todowrite` OpenCode, maks 64 item, status
  `pending|in_progress|completed|cancelled`.
- Tools `todo_write` / `todo_read` — selalu terdaftar; berbeda dari
  `plan_task` (rencana one-shot) dan mission board (orkestrasi multi-bot):
  ini papan progres ringan milik model untuk satu sesi.

## G4 — Discovery UDP + distribusi (P3)

OpenCode memakai mDNS. Tiko memilih **UDP broadcast zero-dependency**:

- **`DiscoveryResponder`** (`packages/tiko_runtime/lib/src/discovery.dart`) —
  jawab probe magic `TIKO-DISCOVER-v1` TEPAT dengan JSON non-sensitif
  `{service, name, version, api_port}`; **opt-in** via
  `api.discovery: true` (default false), port `api.discovery_port`
  (default 47819).
- **`DiscoveryClient`** — broadcast loopback + 255.255.255.255, kumpulkan
  instance unik. CLI: `tiko discover [--port N]`.
- **Wiring agentd** — responder dijalankan di `apps/agentd` bila config
  aktif; dihentikan pada semua path shutdown (termasuk ACP).
- **Distribusi** — `scripts/install.sh`: unduh binary release
  (`tiko-<os>-<arch>`, `agentd-<os>-<arch>`, `SHA256SUMS`) dari GitHub
  Releases, verifikasi SHA256, pasang ke `~/.local/bin`.

## Keputusan desain

| Keputusan | Alasan |
| --- | --- |
| LSP fail-closed | Model harus tahu server tidak jalan, bukan menerima "bersih" palsu |
| Formatter fail-open | Gagal format tidak boleh membatalkan edit yang sudah sukses |
| UDP broadcast, bukan mDNS lib | Tanpa dependensi baru (konvensi repo); loopback/local cukup |
| Discovery opt-in | Jangan bocorkan keberadaan daemon secara default |
| Todo per-sesi write-replaces | Kontrak sederhana ala OpenCode; anti-bengkak konteks (maks 64) |

## Test

- `packages/agent_tools/test/code_intelligence_test.dart` — handshake,
  diagnostics, hover, fail-closed manager, formatter nyata (`dart format`),
  hook gabungan.
- `packages/agent_tools/test/todo_tool_test.dart` — write-replaces,
  isolasi per-sesi, validasi, maks 64, callback `onUpdated`.
- `packages/tiko_runtime/test/code_intelligence_wiring_test.dart` — parse
  config valid/invalid, registrasi tool sesuai config, e2e `write_file`
  memformat via rule.
- `packages/tiko_runtime/test/discovery_test.dart` — find loopback, probe
  asing diabaikan, fallback reusePort.
