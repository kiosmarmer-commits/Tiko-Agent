# Tool parity + orchestrator: penutupan gap terakhir (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Dokumen ini merekam tiga perbaikan terakhir hasil analisis gap (lanjutan docs/23 §4 dan
docs/27). Prinsip sama: **additive-only, fail-closed, tanpa dependensi baru, klaim jujur**.

## 1. Tool `email` — IMAP read client (docs/23 item "email_read/email_search/attachment_download")

`ImapPoller` (`agent_gateway/src/imap_client.dart`) hanya push inbound UNSEEN. Kini ada
klien baca read-only `EmailReadTool` (`agent_gateway/src/email_read_tools.dart`):

- **IMAP4rev1 subset byte-level** tanpa dependensi: `LOGIN`, `SELECT`, `UID SEARCH`,
  `UID FETCH`, `UID STORE +FLAGS (\Seen)`. Reader sadar-literal (`{n}` dibaca biner
  dengan buffer push-back via `StreamIterator`), tag `T<n>`, kredensial di-escape.
- **MIME parser minimal**: header unfold, multipart rekursif (depth cap 6),
  Content-Transfer-Encoding base64/quoted-printable, deteksi attachment via
  Content-Disposition/Content-Type. Keterbukaan jujur: encoded-word RFC 2047 hanya
  base64 utf-8/latin1; HTML di-strip naive.
- **Aksi**: `list` (query `all|unseen|from:<teks>|subject:<teks>`, limit 1–50 default 10),
  `read` (uid → header + body text/plain, clip 6000 char, cap 8 MiB/pesan),
  `attachment` (uid + filename → simpan ke `<workspace>/data/email/<nama-ter-sanitasi>`,
  sanitasi `[a-zA-Z0-9._-]`, cap 8 MiB), `mark_seen` (UID STORE, satu-satunya mutasi).
- **Fail-closed**: tanpa env `TIKO_IMAP_HOST` + `TIKO_IMAP_USER` + `TIKO_IMAP_PASS` →
  error tanpa koneksi sama sekali. `TIKO_IMAP_PORT` default 993, `TIKO_IMAP_MAILBOX`
  default INBOX, `TIKO_IMAP_TLS` default `1` (SecureSocket; `0` plaintext hanya untuk
  server lokal/test). `connector` dapat di-inject untuk test.
- **Registrasi**: `tiko_runtime.dart` cascade `SendMessageTool` (env injeksi map, bukan
  `Platform.environment`).
- **Test**: `email_read_tools_test.dart` (12) — server IMAP palsu loopback
  (`ServerSocket.bind('127.0.0.1', 0)`): fail-closed tanpa kredensial, list (SEARCH +
  FETCH header), query invalid, read multipart + attachment list, attachment tersimpan
  ter-decode + sanitasi path traversal, mark_seen, login gagal tanpa SELECT, koneksi
  putus, cap ukuran pesan.

`email_label` kini **implemented** (update docs/28): action `label` pada tool
`email` (`agent_gateway/src/email_read_tools.dart`) — `UID STORE <uid> ±FLAGS
(<keywords>)`, keyword tervalidasi `^[a-zA-Z0-9_-]+$` ≤64 char, system flag
ditolak kecuali `\Seen` (lihat docs/29).

## 2. Kategori tool deferred → implemented (`agent_tools/src/deferred_tools.dart`)

Empat kategori dari audit parity kini ada (semua fail-closed tanpa konfigurasi/kredensial
relevan, tanpa dependensi baru; `SsrfGuard` + client injektif untuk test):

| Tool | Sumber konfigurasi | Perilaku inti | Risk |
| --- | --- | --- | --- |
| `notify_push` | env `TIKO_NOTIFY_PUSH_URL` (wajib), `TIKO_NOTIFY_PUSH_TOKEN` (opsional, Bearer) | POST JSON `{title, message, priority}`; SSRF guard; timeout 30s | high |
| `ocr_local` | env `TIKO_OCR_BIN` (default `tesseract`) | `Process.run` fixed-binary `tesseract <img> stdout -l <lang>`; path terjail `PathSafety`; ekstensi gambar di-whitelist; binary gagal → error jujur (bukan hasil kosong) | medium |
| `calendar_ics` | tanpa env (file lokal) | parse `.ics` workspace via `PathSafety` (≤8 MiB): unfold RFC 5545, blok `BEGIN:VEVENT`, unescape `\n \, \;`; filter `query` substring + `limit` 1–200; deterministik tanpa jaringan | low |
| `upload_webdav` | env `TIKO_WEBDAV_USER` + `TIKO_WEBDAV_PASS` (harus berdua atau kosong) | HTTP PUT isi file workspace (≤64 MiB) ke URL; basic auth dari env; SSRF guard; Content-Type dari ekstensi | high |

**Masih deferred dengan alasan:** `html_select` (butuh parser CSS selector — konvensi
tanpa dependensi baru belum memadai), `upload_cloud` per-provider (butuh SDK cloud),
parsing PDF/office.

- **Registrasi**: `tiko_runtime.dart` cascade `WebhookPostTool()`.
- **Test**: `deferred_tools_test.dart` (12) — MockClient + `SsrfGuard` stub + skrip
  tesseract palsu: fail-closed tanpa env, payload/header auth, non-2xx jujur, path jail,
  ekstensi ditolak, OCR palsu sukses/exit non-zero, unfold + escape ICS, PUT isi file +
  basic auth, kredensial setengah-setengah ditolak.

## 3. Wiring orchestrator P1.2 → `tiko plan` (docs/23 §4 item 8)

`PlanExecuteOrchestrator` (agent_core, penanda EXPERIMENTAL) sebelumnya nol referensi di
CLI. Kini: **`tiko plan <tujuan> [--max-steps N]`** (`apps/tiko/bin/tiko.dart`).

- LLM = `rt.providers[rt.config.defaultProvider]`; rencana dibangun oleh `orchestrator.run`
  (format `N. langkah :: kriteria`), tiap langkah dieksekusi via
  `rt.chatWithStatus(..., channel: 'plan', sessionId: session.id)` sehingga memakai
  agent loop penuh (tool, audit, policy).
- **Sengaja di level CLI, bukan di dalam agent loop**: `SessionLock` tidak re-entrant —
  langkah plan yang memanggil chat di dalam chat akan deadlock. Ini konsisten dengan
  catatan EXPERIMENTAL di `agent_core/src/orchestrator.dart`.
- Tanpa config baru; fail-closed bila provider default tidak ada.
- **Smoke**: `tiko plan "uji rencana sederhana" --max-steps 2` dengan provider mock —
  alur Rencana → Menjalankan langkah → Selesai berjalan end-to-end.

## 4. Koreksi klaim usang docs/23

- **Item 4 (NL-to-SQL)**: klaim "LLM menyusun SQL masih belum" **usang** — generator
  SQL ber-LLM auxiliar sudah implemented (opt-in `agent.nl_to_sql`, `nl_to_sql_tool.dart`
  + wiring `tiko_runtime.dart`, di atas `sql_guard`). Item kini dicoret dengan rujukan.
- **Item 8 (P1.2)**: diperbarui — tertutup di level CLI (`tiko plan`); wiring dalam
  agent loop tetap dihindari sadar (SessionLock non-re-entrant).

## 5. Status verifikasi

| Package | Hasil |
| --- | --- |
| `agent_gateway` | `dart analyze --fatal-warnings` bersih; `dart test` 501 pass (termasuk 12 test `email`) |
| `agent_tools` | analyze bersih; `dart test` 765 pass (termasuk 12 test deferred tools) |
| `tiko_runtime` | analyze bersih; `dart test` 1004 pass |
| `apps/tiko` | analyze bersih; smoke `tiko plan` + `tiko tools` (5 tool baru terdaftar) |
| `audit_empty_catch.py` | PASS (149 catch kosong seluruhnya bertanda `// best-effort`) |

## 6. Yang tetap tidak dikerjakan (jujur)

- **Environment-blocked**: MLX→GGUF (butuh macOS + `mlx_lm`), device accessibility CI
  (butuh emulator), skor benchmark publik (butuh publikasi eksternal).
- **Deliberate design**: AST tree-sitter penuh — **pembaruan 2026-12-19 (docs/129): Dart kini full AST via `package:analyzer`; tree-sitter multi-bahasa menjadi fase 2** (tanpa dependensi native), gRPC binding,
  voice catalog penuh, cloud memory first-class, `html_select`, `email_label`,
  `upload_cloud` per-provider.
