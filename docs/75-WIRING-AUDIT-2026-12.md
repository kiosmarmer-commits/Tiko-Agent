# 75 — Audit API & Wiring menyeluruh (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Audit cross-check seluruh permukaan API dan penghubung antar komponen
(GUI ↔ daemon, TUI ↔ daemon/runtime, config keys, route GUI). Metode:
ekstraksi pola route (exact/prefix/regex) vs path klien secara
deterministik, bukan review visual.

## 1. Yang diverifikasi SEHAT

| Area | Hasil |
|---|---|
| 116 path `AgentApiClient` vs 109 pola route `http_api.dart` | Semua cocok (termasuk path-item regex: feeds, hooks, tool-hooks, channels/env) |
| `AgentRepository` + `app_state` → `AgentApiClient` | Semua method ada; `health` & `respondConfirm` terpakai |
| 32 route GUI (enum ↔ switch ↔ shell nav) | Lengkap, tanpa route mati |
| Config whitelist API (132 keys) ↔ GUI/CLI | Paritas; `meta.*` & `agent.listing_draft` teregistrasi; fail-closed terjaga |
| `meta_catalog` / `listing_draft` (docs/73) | Ter-wiring di `tiko_runtime` (opt-in, fail-closed) |
| Desktop daemon spawn (`agentd --api`) | Env parity (`AGENT_UI`, `TIKO_NO_BROWSER` dihormati) |
| Slash `/btw` `/compact` `/usage` | Ditangani parser runtime chat → bekerja lokal & daemon |
| Capability snapshot daemon ↔ parser GUI | Paritas field & kosakata status |

## 2. Temuan & perbaikan (PR ini)

### F1 — Starter kontekstual GUI sebagian mati (GUI ↔ daemon)

`_contextualStarters` (PR #404) mencocokkan id grup kapabilitas
`web/browser` dan `schedule/cron`, tetapi `capabilityStatus()` hanya
memancarkan 7 id (`chat_provider`, `memory_embed`, `memory_external`,
`mcp`, `plugins`, `routine`, `tools`) — chip `starterWebPrompt` dan
`starterSchedulePrompt` tidak pernah muncul.

**Fix (daemon-side, sinyal riil):** dua grup baru di
`capabilityStatus()`:

- `browser` — status `connected` bila ada tool browser/web di registry
  (`cdp_browser`, `web_fetch`, `web_search`, nous portal browser),
  `available` bila tidak.
- `scheduler` — status `configured` bila ada job terjadwal di JobStore,
  `available` bila kosong.

GUI tidak diubah — pencocokan id eksisting kini menerima sinyal asli.
Test: `capability_status_test.dart` diperluas.

### F2 — TUI daemon-mode: `/doctor` & `/status` tidak ditangani

Mode lokal menangani keduanya, mode remote tidak — padahal `/help`
menjanjikan; input diteruskan sebagai teks chat ke agent.

**Fix:** handler remote kini memanggil `TikoRemoteClient.doctor()`
(baru — `GET /v1/doctor`, kosong fail-closed untuk daemon lama) dan
`remote.status()` (`GET /v1/status`, sudah ada).

### F3 — `SlashCommandRegistry` dead code + tiga daftar perintah terpisah

Registry 16 perintah (dengan deskripsi + fuzzy match + test) tidak pernah
dipakai TUI; completer memakai `chatCommands` (10 perintah, duplikat
manual); `/help` hardcode ketiga. Enam perintah registry (`activity`,
`history`, `insights`, `memory`, `model`, `pause`, `plan`, `resume`,
`session`, `skills`) tidak punya handler → autocomplete menjanjikan
perintah mati.

**Fix:** satu sumber kebenaran —

- `SlashCommandRegistry.builtin` dipangkas ke 10 perintah yang
  benar-benar ditangani (handler TUI atau parser runtime), dengan
  deskripsi Indonesia.
- `chatCommands` (tiko_cli) diturunkan dari registry.
- `/help` TUI (lokal & remote) diturunkan dari `tuiHelpLines()` — teks
  dari deskripsi registry.

Perintah tambahan (history/memory/model/dll) bisa didaftarkan kembali
begitu handler-nya ada — cukup tambah entri registry + handler.
(Tindak lanjut: docs/76 mendaftarkan ulang `history`, `insights`,
`memory`, `pause`, `resume`, `skills` — kini 16 perintah dengan handler
lokal + remote.)

## 3. Catatan documentation-only (tidak diubah)

- `POST /v1/confirm` — **dihapus** (tindak lanjut audit ini): tidak
  dipakai klien mana pun (GUI memakai `/v1/approvals/<id>`); endpoint kini
  mengembalikan 404 dan test penghapusannya ada di
  `http_api_approval_test.dart`.
- GUI sudah mencoba sintesis `/v1/voice/tts` melalui `voice_service` dengan
  fallback `flutter_tts`; katalog `/v1/voice/tts/providers` juga ditampilkan
  read-only pada Settings. Client API mendukung field opsional `voice`/`model`,
  tetapi tidak ada dropdown provider yang tidak berfungsi.

## 4. Pengujian

- `capability_status_test.dart`: grup `browser` & `scheduler` wajib ada.
- `slash_commands_test.dart`: disesuaikan ke builtin 10 perintah.
- `tiko_cli_test.dart`: paritas `chatCommands` ↔ registry, `tuiHelpLines`
  memuat semua perintah; ekspektasi completer lama tetap lulus
  (`/q`→quit, `/e`→exit, `/s`→`[/status, /settings]`).
- Dart analyze/test dijalankan CI (sandbox tanpa Dart SDK).
