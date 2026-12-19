# 31 — Roadmap Infrastruktur Tool & Manajemen Kredensial (R1–R7)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


**Terakhir diperbarui:** 6 Desember 2026.
**Status:** R1–R4, R6, R7 **IMPLEMENTED** di PR ini (bukti test deterministik);
R5 **SUDAH ADA SEBELUMNYA** — tidak butuh perubahan kode, hanya verifikasi.

## 0. Konteks

Analisis gap tool/infrastruktur (pembanding: BFCL v3, Hermes agent parity,
LangChain/OpenAPI tooling, Awesome-LLM-tool papers) menghasilkan tujuh
rekomendasi prioritas. Dokumen ini adalah kontrak implementasinya; jangan
klaim "implemented" sebelum bukti test ada di `main`.

Prinsip yang dipertahankan: fail-closed tanpa kredensial/konfigurasi, tanpa
dependensi pub baru, secret tidak pernah tampil di output model/CLI, dan
semua test deterministik tanpa jaringan (transport/CLI di-inject).

## 1. Ringkasan status

| # | Item | Status | Lokasi utama |
|---|------|--------|--------------|
| R1 | CLI `tiko credential list/show/rotate/revoke` + stats di SecuritySnapshot/GUI | Implemented | `apps/tiko/lib/credential_cli.dart`, `apps/tiko/bin/tiko.dart`, `packages/agent_security/lib/src/credential_manager.dart`, `apps/agent_flutter/lib/ui/security_view.dart` |
| R2 | TTL + rotasi terjadwal kredensial | Implemented | `CredentialManager.enforceRotation` + `agent.credential_max_age_days` (default 90, 0=off) + enforce saat startup |
| R3 | Tool `db_query` read-only (psql/mysql/sqlite3) | Implemented | `packages/agent_tools/lib/src/db_query_tool.dart` |
| R4a | Tool `xlsx_read`/`xlsx_write` (OOXML, tanpa dep baru) | Implemented | `packages/agent_tools/lib/src/xlsx_tools.dart` |
| R4b | Kalender dua arah: `calendar_ics_write` + `calendar_gcal` (REST v3 opt-in) | Implemented | `packages/agent_tools/lib/src/calendar_tools.dart` |
| R5 | Lazy tool-schema expansion | Sudah ada sebelumnya | `tool_search` meta-tool + `agent.tool_subset_threshold`/`tool_subset_k` (P2-2) + `mcp.lazy_schemas`; diverifikasi ulang tanpa perubahan |
| R6 | Eval BFCL-style: irrelevance, parallel-call, multi-turn | Implemented | `packages/agent_core/lib/src/eval_harness.dart` (kinds `tool_irrelevance`, `tool_parallel`, `tool_multi_turn`) |
| R7 | OAuth generik: `oauth_connect`/`oauth_status` | Implemented | `packages/agent_tools/lib/src/oauth_connection.dart` + YAML `oauth.connections` |

## 2. R1 — CLI kredensial + stats snapshot

- `tiko credential list [--json]`: ringkasan per provider (count, usage,
  failures) + entri per id dengan **key selalu dimasked** (`sk****et`).
- `tiko credential show <ID|PROVIDER>`, `rotate <ID>` (catat rotasi manual:
  usia TTL disetel ulang, counter dibersihkan), `revoke <ID> [--yes]`
  (konfirmasi wajib; non-interaktif wajib `--yes`).
- Storage default mengikuti home profil (docs/30): `<home>/data/credentials.json`;
  didukung `--profile NAME` dan `TIKO_HOME`.
- Security Center: `GET /v1/security` → `credentials.total`,
  `credentials.providers`, `credentials.max_age_days`; GUI menampilkan pill
  `creds N @ M provider · TTL Xd` (tanpa nilai key, read-only).

## 3. R2 — TTL + rotasi terjadwal

- `CredentialManager.enforceRotation(maxAge, now)`: entri dengan usia sejak
  `createdAt` > TTL di-revoke dari pool; idempoten (tidak menulis ulang saat
  tidak ada korban); mengembalikan daftar id untuk audit.
- Config `agent.credential_max_age_days` (default 90; `0` atau negatif = off).
  Enforce berjalan saat startup runtime (best-effort; kegagalan tidak
  menggagalkan startup).
- `markRotated(id)`: catat rotasi manual (CLI R1); `stats()`,
  `entriesForProvider`, `findCredential` memberi tampilan aman-tanpa-key.

## 4. R3 — db_query read-only

- Driver via CLI host yang sudah terpasang: `psql`, `mysql`, `sqlite3`.
- Fail-closed berlapis:
  - hanya statement tunggal; kata kerja di-whitelist
    (`select|with|explain|show|describe|desc|pragma`); `;` di tengah ditolak;
  - `psql` dibungkus `BEGIN READ ONLY; … ROLLBACK;` (guard server-side);
  - `sqlite3` pakai URI `file:<path>?mode=ro` dan path wajib di workspace;
  - kredensial hanya lewat referensi `env:VAR` (DSN libpq / `MYSQL_PWD`);
    nilai env di-redact dari output;
  - binary tidak ada → error jelas, tanpa instalasi otomatis.

## 5. R4 — Spreadsheet & kalender

- `xlsx_read`: ZIP+XML (paket `archive` yang sudah jadi dep) — sharedStrings,
  inline string, angka, boolean, formula-string; `list_sheets`; mode header
  (baris pertama jadi kolom) atau raw; batas baris default 200 (maks 5000).
- `xlsx_write`: menulis workbook minimal deterministik (inline string,
  num, bool) ke path di workspace; menimpa bila ada.
- `calendar_ics_write`: buat/tambah VEVENT ke file `.ics` di workspace
  (UID deterministik, UTC stamps, escape teks iCalendar); menolak file
  non-VCALENDAR.
- `calendar_gcal`: Google Calendar REST v3 `list`/`create`; **opt-in penuh**
  — token OAuth dari `env:VAR`; tanpa token → ditolak; transport injectable.

## 6. R6 — Eval BFCL-style

- Kind baru di harness (P1-6): `tool_irrelevance` (lolos = tanpa panggilan
  tool), `tool_parallel` (set tool **persis** target — tanpa kurang/lebih/
  dobel), `tool_multi_turn` (giliran berurutan dengan state; kegagalan satu
  giliran menggagalkan kasus dengan sebab `giliran N: …`).
- `EvalCase` bertambah `expected_parallel_tools` dan `turns` (roundtrip
  JSON lengkap); `EvalReport` bertambah `tool_irrelevance_rate`,
  `tool_parallel_rate`, `tool_multi_turn_rate` di summary.

## 7. R7 — OAuth generik

- YAML `oauth.connections.<name>`: `authorize_url`, `token_url` (wajib
  HTTPS), `client_id`/`client_secret` (wajib `env:VAR`), `scopes`,
  `redirect_port` (0 = ephemeral), `pkce` (default on).
- `oauth_connect`: authorization-code + PKCE S256, loopback 127.0.0.1,
  pengecekan `state` (anti-CSRF), timeout 5 menit; token diserahkan ke sink
  (runtime → `CredentialManager`, provider `oauth:<name>`, ikut tersegel
  saat `TIKO_SECRET_PASSPHRASE` disetel). Token tidak pernah masuk konten
  tool. Hook `onAuthorizeUrl` tersedia untuk GUI (buka browser).
- `oauth_status`: status koneksi/token tanpa nilai token.
- Koneksi tidak valid → `ConfigIssue` non-fatal (startup tetap jalan).

## 8. R5 — Lazy tool-schema (verifikasi)

Sudah terimplementasi sebelumnya dan diverifikasi ulang: meta-tool
`tool_search`, subset relevan ketika registry > `agent.tool_subset_threshold`
(default 24) dengan `agent.tool_subset_k` (default 20), dan
`mcp.lazy_schemas` untuk tool MCP. Tidak ada perubahan kode; lihat
`packages/tiko_runtime/lib/src/tiko_runtime_internals.dart` (P2-2).

## 9. Test & kontrak

- `packages/agent_security/test/credential_manager_test.dart` — R2 (TTL,
  idempoten, markRotated, stats tanpa key).
- `apps/tiko/test/credential_cli_test.dart` — R1 (masked, profile fallback,
  rotate, revoke `--yes`, exit codes).
- `packages/agent_tools/test/db_query_tool_test.dart` — R3.
- `packages/agent_tools/test/xlsx_tools_test.dart` — R4a (roundtrip).
- `packages/agent_tools/test/calendar_tools_test.dart` — R4b.
- `packages/agent_tools/test/oauth_connection_test.dart` — R7 (alur penuh
  loopback, anti-CSRF, fail-closed).
- `packages/agent_core/test/eval_harness_bfcl_test.dart` — R6.
- `packages/tiko_runtime/test/fase15_tool_infra_test.dart` — registrasi tool
  baru + snapshot kredensial + enforce TTL startup.

Semua test deterministik tanpa jaringan; CLI proses dan HTTP transport
di-inject. `dart analyze` bersih (0 error) untuk agent_security, agent_core,
agent_tools, tiko_runtime, dan apps/tiko.
