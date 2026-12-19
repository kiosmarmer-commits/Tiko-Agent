# 34 — Audit UI/UX Menyeluruh & Perbaikan (Desember 2026)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


> **Status:** dokumen hasil audit UI/UX menyeluruh atas repo (GUI Flutter,
> TUI CLI, CLI simpul) beserta rincian perbaikan yang diimplementasi pada
> branch ini. Semua klaim diverifikasi terhadap source + test pada saat
> penulisan; batasan yang tidak bisa diverifikasi di sandbox dinyatakan jujur.

## 1. Ringkasan perbaikan yang diimplementasi

| Item | Temuan | Perbaikan | Status |
|---|---|---|---|
| P0.1 | String UI hardcoded (id saja) tersebar di 20+ file view | Migrasi ~90 key ARB baru (id+en), `flutter gen-l10n`, 22 file view/test diperbarui | Implemented — `flutter test` 558+ pass |
| P0.2 | Tidak ada opsi kontras tinggi; border/muted rendah kontras | Setting in-app `ui.highContrast` (Settings → aksesibilitas), token tema `outline`/`muted`/border diperkuat saat aktif, mengikuti `MediaQuery.highContrastOf` | Implemented + 3 test baru |
| P0.3 | Attachment dituduh tidak E2E (docs/11 #5) | **Temuan usang** — wiring E2E sudah ada: `http_api.dart:_parseAttachments` → `InboundMessage.attachments` → `tiko_runtime_internals.dart:_attachImages` (fail-closed, maks 4 gambar × 4 MiB) → thumbnail di GUI. Lihat §3 | Docs dikoreksi |
| P1.x | Chat daemon-mode di CLI tiko tertinggal dari TUI: tanpa streaming, tanpa progress tool, tanpa trace | `remote.chatStream` (SSE `POST /v1/messages`), `RemoteToolTrace`, `mintTicket`, `cancelTurn` (WS via ticket 30s), REPL tiko memakai `TuiProgress` + ringkasan trace/token | Implemented + 5 test baru (`remote_client_stream_test.dart`) |
| P1.x | Warna status `tiko doctor` & error command tidak TTY-aware | `[OK]/[WARN]/[FAIL]` memakai `TuiTheme.terminalColorAllowed()`; `NO_COLOR` dan pipe menghasilkan output polos | Implemented |
| P2.8 | `apps/agent_cli` legacy duplikatif dengan `tiko` daemon-mode | Diarsipkan ke `archive/agent_cli` (keluar dari workspace pub), dibersihkan dari `install.sh`, `scripts/validate.sh`, `scripts/compile_release.sh`, CI (analyze/test/build), release.yml (compile + attestation), self-update (`kUpdateBinaries`), dan seluruh docs | Implemented |
| P2.9 | Output CLI simpul tidak konsisten: mayoritas command JSON-first, tapi `template list/create`, `search-save/list`, `export-html/graph` mencetak teks bebas | Konversi ke JSON (schema `saved`/`format`/`templates`/`searches` dengan `toJson()` bawaan model) | Implemented |
| P1.5 | `main.dart` 4.892 baris sulit dirawat | Ekstraksi bertahap: `DashboardPage` → `lib/ui/dashboard_page.dart`; kluster chat (`ChatPage` + `_Composer` + `showSlashCommandHelp`) → `lib/ui/pages/chat_page.dart`; halaman shell (`ApprovalsPage`/`SessionsPage`/`DaemonStatusCard`/`MorePage`) → `lib/ui/pages/shell_pages.dart`; lanjutan: `_AgentAppState` (state + dispatch route) → `lib/app_state.dart` sebagai part library (pola part yang sama dengan tiko_runtime). `main.dart` kini 168 baris (entry point + `AgentApp`); state tetap di `_AgentAppState` | Implemented |
| P2.7 | ListView tanpa virtualisasi | **Diputuskan tidak diubah**: semua ListView non-builder terbukti bounded (model picker shrinkWrap, dashboard Wrap of InfoCards, approvals di-cap daemon `tiko_runtime.dart` `maxRuns.clamp(1, _maxRuns)`, settings menu). Virtualisasi = optimasi prematur | Docs (keputusan) |

## 2. Verifikasi

- `dart analyze --fatal-warnings` bersih di: `packages/tiko_runtime`, `apps/tiko`, `apps/simpul`, `packages/agent_core`, `packages/agentd`, `packages/agent_*` (workspace), `apps/agent_flutter` (`flutter analyze`).
- `dart test`: tiko_runtime (termasuk 5 test streaming baru), tiko (self-update 2 biner), simpul, agent_core (642 pass).
- `flutter test` (agent_flutter): 561 pass.
- `flutter build web`: sukses.
- `bash install.sh` + `tiko setup --provider mock --smoke` + `tiko doctor --probe`: sukses di sandbox.
- `python3 scripts/audit_empty_catch.py .`: bersih.
- Catatan sandbox: kegagalan `apps/simpul/test/bridge_test.dart` ("serve process speaks MCP over stdio") **pre-existing** — terverifikasi gagal juga di tree bersih sebelum perubahan (spawn `dart run` pada sandbox ini tidak membuang stdout line tepat waktu); bukan regresi.

## 3. Koreksi docs/11 temuan #5 (attachment)

Klaim "attachment tidak dikonsumsi runtime" sudah usang. Rantai lengkap:

1. `agent_gateway/src/http_api.dart` — `_parseAttachments` menerima
   `attachments: [{name, mime, data_base64}]` pada `POST /v1/messages` (dan WS).
2. `InboundMessage.attachments` dibawa ke runtime.
3. `tiko_runtime_internals.dart` — `_attachImages` meng-embed gambar ke
   konteks chat, **fail-closed** (max 4 gambar, masing-masing ≤ 4 MiB).
4. GUI: composer attachment + thumbnail di bubble (`main.dart`/`attachment_picker*`).

## 4. Keputusan & batasan yang dinyatakan jujur

- **Virtualisasi (P2.7):** tidak diimplementasi; semua list terbukti bounded
  (bukti di §1). Re-evaluasi hanya bila muncul list unbounded baru.
- **`tiko_widgets` kini punya bundle label terpusat (`TikoWidgetLabels`):**
  semua string user-visible di package ('Kirim', 'Salin kode', 'Kode tersalin',
  pesan error genui/a2ui, label media, dll.) dikumpulkan di satu class dengan
  default Indonesia + `TikoWidgetLabelsScope` (pola sama dengan
  `StatusLabelsScope`). Host aplikasi menimpanya untuk bahasa lain tanpa
  mengubah 30+ call site; scope sudah di-wiring di builder `AgentApp`.
- **Dekomposisi main.dart (P1.5):** selesai — dashboard, kluster chat
  (`ui/pages/chat_page.dart`), dan halaman shell (`ui/pages/shell_pages.dart`)
  terekstrak dengan pola widget presentasional; state orkestrasi tetap di
  `_AgentAppState`.
- **Golden test layar inti (anti-regresi visual):** tersedia di
  `apps/agent_flutter/test/golden_screens_test.dart` untuk 4 layar —
  `DesktopShell`, `ApprovalsPage`, `SessionsPage`, `MorePage` — dirender dengan
  tema asli `TikoTheme` (mode gelap default) pada viewport 1400×900 @ dpr 1.0.
  Regenerasi baseline: `flutter test --update-goldens test/golden_screens_test.dart`.
  Versi Flutter CI di-pin (3.47.5) sehingga PNG golden reproducible lintas
  mesin. Chat sengaja belum dibgolden — butuh `ChatController` penuh + daemon.
- **Verifikasi screen-reader/perangkat runtime** tidak mungkin di sandbox
  (tanpa emulator/device). Setting kontras tinggi & text scale diverifikasi
  level widget-test, bukan perangkat nyata.
- **Warna TTY:** pipeline/`NO_COLOR` terverifikasi polos; render warna asli
  tidak terverifikasi visual di sandbox (Dart tidak mendeteksi TTY palsu).
