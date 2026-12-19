# Paritas penuh hasil analisis 60 sumber: MCP 2026-07-28, A2A signing, RBAC, benchmark, tool extended, durable plan (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Dokumen ini merekam implementasi penuh (bukan partial) dari gap terakhir hasil analisis
pembanding 60 sumber eksternal (lanjutan docs/24, docs/26, docs/27, docs/28). Prinsip
sama dengan docs/28: **additive-only, fail-closed, tanpa dependensi baru di luar yang
sudah ada (package `html` dan `archive` untuk parser), klaim jujur**.

## 1. MCP Streamable HTTP stateless — protokol 2026-07-28

Implementasi spesifikasi MCP 2026-07-28 (SEP-2243 dan pengikutnya) di samping jalur
legacy session-based yang tetap utuh:

- **Deteksi stateless**: header `mcp-protocol-version: 2026-07-28` ATAU
  `params._meta['io.modelcontextprotocol/protocolVersion']`. Jalur legacy (handshake +
  session id) tidak berubah — regresi dilindungi test khusus.
- **Header routing wajib**: setiap POST stateless wajib membawa `Mcp-Method` dan
  `Mcp-Name` (untuk `tools/call`). Header hilang atau tidak cocok dengan body →
  JSON-RPC error `-32602` tanpa eksekusi.
- **`resultType` wajib**: setiap respons sukses membawa `resultType: 'complete'`;
  handle task membawa `resultType: 'task'`.
- **`server/discover`** menggantikan discovery lama: respons memuat `protocolVersion`,
  `serverInfo`, `capabilities`, dan `extensions` (`io.modelcontextprotocol/tasks`
  versi `1.0`).
- **List cacheable**: respons `tools/list` dan `prompts/list` stateless diberi
  `ttlMs: 60000` + `cacheScope: 'server'`.
- **Tasks extension (poll-based)**: `tools/call` dengan `params.task` → respons
  `{'resultType': 'task', 'task': {taskId, status: 'working', createdAt}}`, eksekusi
  berjalan di background (`unawaited`), polling via `tasks/get`, pembatalan via
  `tasks/cancel`. Gagal di background → status `failed` + result `isError`. Cap
  in-memory 128 task dengan eviksi tertua (`_reapStatelessTasks`); `stop()` mengosongkan.
- **Lokasi**: `agent_tools/src/mcp/http_server.dart` (konstanta `statelessProtocolVersion`,
  `tasksExtensionUri`, `_maxStatelessTasks`) + `'2026-07-28'` di `_supportedProtocolVersions`
  (`agent_server.dart`).
- **Test**: `mcp_http_stateless_test.dart` (10) — tools/list stateless (resultType +
  ttlMs + cacheScope), tools/call, mismatch `Mcp-Method`/`Mcp-Name` → -32602, header
  hilang → -32602, `server/discover`, siklus task create→poll→completed, tasks/get
  unknown → -32602, tasks/cancel, regresi jalur legacy session.

## 2. A2A Agent Card signing (JWS HS256)

- **`signAgentCardJws` / `verifyAgentCardJws` / `verifyAgentCardSignatures`**
  (`agent_tools/src/a2a_card_signing.dart`): JWS compact HS256. Kartu memuat kolom
  `signatures: [{protected, signature}]` — **detached**: payload yang ditandatangani
  adalah kartu tanpa kolom `signatures` (`agentCardSigningInput`), sehingga verifier
  dapat merekonstruksi input dari kartu itu sendiri. Perbandingan byte konstanta-waktu
  (`constantTimeBytesEquals`).
- **Sidecar**: `GET /.well-known/agent-card.jws` → `application/jose` (JWS compact).
  Tanpa env `TIKO_A2A_CARD_KEY` → 404 + pesan jujur "card signing tidak dikonfigurasi"
  (fail-closed, bukan kartu kosong).
- **Lokasi**: `agent_tools/src/a2a_server.dart` (param constructor `cardSigningKey`,
  route sidecar).
- **Test**: `a2a_card_signing_test.dart` (8) — roundtrip sign/verify, tamper payload
  ditolak, input detached tidak memuat `signatures`, sidecar 404 tanpa key, sidecar
  200 dengan key.

## 3. RBAC API keys di gateway HTTP

- **`TIKO_API_KEYS`** (format `key:role;key2:role2`, diparse `parseApiKeysSpec` di
  `agent_gateway/src/http_api.dart`, dibaca agentd di boundary env): peran `viewer`
  (hanya GET/HEAD), `operator` (semua kecuali DELETE dan prefix `/v1/config`,
  `/v1/backup`, `/v1/auth`), `admin` (penuh). Role tidak dikenal diabaikan saat parse
  (fail-closed). Token utama/cookie UI tetap akses penuh; `/health` tetap publik;
  `/v1/auth/ticket` ditangani sebelum dispatcher sehingga tetap mewajibkan token utama
  (by design, didokumentasikan di test).
- **Denial**: 401 `unauthorized` bila tanpa key yang dikenal; 403 `forbidden` dengan
  pesan peran + method + path.
- **Lokasi**: `agent_gateway/src/http_api.dart` (`_apiKeyRole`, `_roleAllowed`,
  `validApiRoles`) + `apps/agentd/bin/agentd.dart` (injeksi env).
- **Test**: `http_api_rbac_test.dart` (8) — parser, viewer GET ok / POST 403, operator
  POST ok / DELETE 403 / `/v1/config` 403 / `/v1/backup` 403 / `/v1/auth/ticket` 401,
  admin DELETE ok, key asing 401, regresi token utama, `/health`.

## 4. Benchmark tool-call + CLI `tiko bench`

- **`runToolCallEval`** (`agent_tools/src/tool_call_eval.dart`): dataset kasus
  `ToolCallCase` (prompt + expected `ToolInvocation`), caller injectable, laporan
  `ToolCallEvalReport` (total/passed/passedExact/passedLoose/passRateExact/
  passRateLoose/durationMs). `passed` = tidak error **dan** exact match. Equality
  argumen order-insensitive via `_canonicalJson` (sort kunci rekursif). Error caller
  per kasus dicatat tanpa menghentikan run.
- **Dataset built-in 15 kasus** read-only (weather, web-search, url-fetch, file-read,
  email-send, calendar-create, unit-convert, calculator, multi-call dua kota,
  no-tool-needed, reminder, translate, stock-price, http-get). Roundtrip
  `ToolCallDataset.encode`/`decode` untuk dataset JSON eksternal.
- **CLI**: `tiko bench [--dataset <json>] [--llm]` — caller heuristik default
  (token match nama tool) untuk baseline deterministik tanpa API key; `--llm` memakai
  provider default via `rt.chatWithStatus` (ekstraksi array JSON dari teks). Exit 0
  hanya bila semua kasus lulus.
- **Skor benchmark publik tetap deferred**: butuh publikasi eksternal (leaderboard
  pihak ketiga) di luar scope repo.
- **Lokasi**: `agent_tools/src/tool_call_eval.dart` + `apps/tiko/bin/tiko.dart`
  (`case 'bench'`).
- **Test**: `tool_call_eval_test.dart` (8) — exact, order-insensitive, loose vs exact,
  multi-call swap/missing, error caller → gagal tapi run selesai, roundtrip dataset,
  baseline heuristik no-tool.

## 5. Tool extended penuh (`agent_tools/src/extended_tools.dart`)

Semua tool teregistrasi di cascade `tiko_runtime.dart` (env injeksi map, bukan
`Platform.environment`):

| Tool | Sumber | Perilaku inti | Fail-closed |
| --- | --- | --- | --- |
| `html_select` | argumen `html` atau `path` (jail `PathSafety`, ≤8 MiB) | CSS querySelectorAll via package `html`; argumen `attr`, `limit` clamp 1..500 (default 50); output bernomor | HTML invalid → hasil jujur, bukan crash |
| `email_label` | env IMAP yang sama dengan tool `email` | `UID STORE <uid> ±FLAGS (<keywords>)` (`+FLAGS` default, `-FLAGS` bila `remove: true`); keyword `^[a-zA-Z0-9_-]+$` ≤64 char; system flag ditolak kecuali `\Seen` | keyword invalid/injeksi ditolak sebelum dikirim |
| `upload_s3` | env `TIKO_S3_BUCKET`, `TIKO_S3_ACCESS_KEY_ID`, `TIKO_S3_SECRET_ACCESS_KEY` (wajib), `TIKO_S3_REGION` (default us-east-1), `TIKO_S3_ENDPOINT` (default AWS, path-style — kompatibel MinIO) | PUT payload dari `path` (jail, ≤64 MiB) atau `data`; SigV4 penuh (`buildSigV4Headers`): canonical request disort, `x-amz-date` selalu ditandatangani, `x-amz-content-sha256` hanya saat `s3: true`; key divalidasi (segmen `.`/`..` ditolak); SSRF guard | tanpa env wajib → error tanpa request jaringan |
| `doc_extract` | file lokal terjail (≤32 MiB) | PDF: FlateDecode + operator `Tj`/`TJ`, deteksi `/Encrypt` → error jujur; DOCX: `word/document.xml` per paragraf; XLSX: sharedStrings + sheet → baris `A1: val`; maxChars clamp 200..100000 (default 20000) | format tak didukung → error jujur |
| `mlx_convert` | env `TIKO_MLX_BIN` (default `mlx_lm.convert`) | `Process.run` fixed-binary `--mlx-path`/`--gguf-path`; argumen model dijail bila tampak path | binary absen / exit ≠ 0 → error jujur (stderr clip 500) |

- **Verifikasi SigV4**: `buildSigV4Headers` diverifikasi terhadap **vektor resmi AWS**
  (suite get-vanilla): signature `5fa00fa31553b73ebf1942676e86291e8372ff2a2260956d9b8aae1d763fbf31`,
  `SignedHeaders=host;x-amz-date` — test di `extended_tools_test.dart` plus konsistensi
  signature server-side lewat fake HTTP.
- **Test**: `extended_tools_test.dart` (18) — html_select (attr/limit/jail), doc_extract
  PDF (bytes terkompresi, bukan decode utf8)/DOCX/XLSX/terenkripsi, upload_s3 (vektor
  AWS, konsistensi server-side, tanpa env, path traversal), mlx_convert (fake script
  sukses/exit non-zero/absen), registrasi env injeksi.

## 6. Durable plan-execute + `tiko plan --resume`

- **`PlanExecuteState`** (`agent_core/src/orchestrator.dart`): goal/steps/nextStep/
  completedOutcomes, `tryDecode` fail-closed (korup → null). `PlanExecuteOrchestrator.run`
  menerima `resumeState` (lanjut tanpa panggil planner ulang — diverifikasi test
  `planCalls == 0`) dan callback `onStateChange` — **persist dilakukan pemanggil**,
  library tetap bebas I/O (additive).
- **CLI**: `tiko plan --resume` — state di `<dataDir>/plan_state.json` (ditulis pada
  tiap `onStateChange`, best-effort). Tidak ada file → stderr + exit 2; korup → stderr
  + exit 2; complete → emit + hapus file. Setelah run selesai → file state dihapus.
- **Test**: `plan_execute_orchestrator_test.dart` (PLAN-EXEC-1..7) — termasuk resume
  tanpa plan ulang, pesan "Melanjutkan plan", state hilang/korup, complete-idempotent.

## Verifikasi (snapshot sesi ini)

- `dart analyze --fatal-warnings`: agent_core, agent_tools, agent_gateway, tiko_runtime,
  apps/agentd, apps/tiko — semua "No issues found!".
- `dart test`: agent_core 611, agent_tools 809, agent_gateway 510, tiko_runtime 1004
  (~1 skipped) — semua lulus.
- `python3 scripts/audit_empty_catch.py .` → PASS (155 marker best-effort).
- Smoke CLI: `tiko bench` (heuristik) dan `tiko plan --resume` (error jujur tanpa
  state tersimpan) berjalan; artefak smoke dibersihkan sebelum commit.

## Hardening MCP (T4): audit log + delimiting output proxy

- **Audit log append-only** (`McpAuditLog` di `mcp_guard.dart`): JSONL
  append-only fail-open (gagal tulis tidak menghentikan run), ring buffer
  memori bounded 200 entri, digest argumen `sha256` 16-hex (isi mentah
  tidak pernah ditulis). Wiring: `McpToolLoader(auditLogPath: ...)`
  (registry cfg) → setiap `McpProxyTool` mencatat event `tool_call`
  `{event, server, tool, ok, durationMs, argsDigest}` dan event
  `tool_registration` per server.
- **Delimiting output proxy**: `McpProxyTool.run` menjamin keluaran server
  selalu diselimuti envelope `<untrusted_data source="mcp:...">` — impl
  `McpToolServer` sembarangan yang membungkus sendiri tetap dinetralkan
  bagian isinya (tag pembuka/penutup asli dipertahankan, forge envelope
  di tengah di-escape), dan `structuredContent` selalu diselimuti envelope
  terpisah `#structured`.
- **Test**: `mcp_hardening_test.dart` (4) — JSONL + ring buffer, fail-open
  `/proc`, digest stabil tanpa isi mentah, envelope tunggal + netralisasi
  forge + audit entry + envelope `#structured`.

## Tetap deferred (jujur, dengan alasan)

| Item | Alasan |
| --- | --- |
| Voice realtime full-duplex | Butuh WebRTC/infra telepon (server signaling + audio pipeline) di luar scope repo |
| Computer use CI harness | Butuh emulator/OS environment (OSWorld-class) yang tidak dapat direproduksi deterministik di unit test |
| Skor benchmark publik | Butuh publikasi eksternal/leaderboard pihak ketiga |
| Tree-sitter AST penuh | **Pembaruan 2026-12-19 (docs/129):** Dart kini full AST via `package:analyzer`; AST-lite chunking (docs/28) tetap untuk bahasa non-Dart; tree-sitter multi-bahasa menjadi fase 2 |
| gRPC transport | Konvensi repo tanpa dependensi baru; JSON-RPC/HTTP sudah menutup kebutuhan interop |
