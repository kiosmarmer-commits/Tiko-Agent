# docs/61 — Wiring UI/UX: Plan Gate GUI+CLI, Status Otonomi, Events Instan, Kartu Laporan Otonom

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


**Tanggal:** Desember 2026
**Status:** diimplementasikan (PR draft), **additive** — semua parameter baru opsional dengan default yang membuat tampilan lama identik (golden-safe).

---

## 1. Ringkasan

Audit UI/UX (read-only, Desember 2026) menemukan 3 gap wiring signifikan dan beberapa area optimasi. Dokumen ini mencatat perbaikan yang di-delivery dan batasan yang **secara sadar tidak** diubah (jujur, tanpa klaim kelengkapan).

## 2. Perbaikan (gap wiring)

### 2.1 Plan gate kini punya permukaan user (GUI + CLI) — 🔴 → selesai

Sebelumnya: tool `plan_submit` menunggu `awaiting_approval` (`agent_tools/lib/src/plan_gate.dart`), daemon menyediakan `GET/POST /v1/plans` (`agent_gateway/lib/src/http_api.dart`), event `plan.submitted` di-emit — tetapi **tidak ada satu pun UI yang memanggilnya** (docstring `plan_gate.dart` menjanjikan "GUI, atau CLI"). Kini:

- **CLI**: `tiko plans [--session K]` (daftar rencana), `tiko plans approve <id> [--reason T]`, `tiko plans reject <id> [--reason T]` — handler `_handleRemotePlans` di `apps/tiko/bin/tiko.dart`, pola token/RuntimeLock identik `tiko approvals`; 404 → pesan "Rencana tidak ditemukan" + exit 1 (fail-closed, tanpa klaim sukses palsu).
- **Runtime client**: `TikoRemoteClient.plans({String? sessionId})` + `decidePlan(id, {required bool approve, String? reason})` (`packages/tiko_runtime/lib/src/remote_client.dart`), 404 → `null`.
- **GUI**: `AgentApiClient.plans()` + `decidePlan()` (`apps/agent_flutter/lib/agent_api_client.dart`); state `plans` di-refresh bersama admin refresh (`app_state.dart`); halaman Approvals menampilkan seksi **"Rencana menunggu persetujuan"** (kartu maks 20 waiting dengan tombol setujui/tolak + riwayat 10 keputusan terakhir) — `apps/agent_flutter/lib/ui/pages/shell_pages.dart`.
- **Golden-safe**: seksi tidak dirender bila `plans` kosong atau `onDecidePlan == null` (daemon lama) → test golden lama tetap valid byte-per-byte.

### 2.2 Status otonomi terlihat dari Security Center — 🔴 → selesai

Sebelumnya: `securitySnapshot()` tidak memuat mode permission efektif/profil otonomi/godmode, sehingga operator tidak bisa memverifikasi dari UI apakah autopilot sedang aktif. Kini snapshot (`packages/tiko_runtime/lib/src/tiko_runtime.dart`) memuat key **`autonomy`** (read-only): `profile` (`off|autopilot`), `godmode`, `permission_mode_effective`, `report_channel`, `mission_max_per_cycle`, `tool_maker_per_day`, `team_replan_max`. GUI menampilkan **kartu Status Otonomi** di Security Center (`security_view.dart`) — tidak dirender bila daemon lama belum menyediakan key (fail-open render).

Perubahan setelan tetap **operator-only** via config file + restart (docs/60 §6): snapshot ini read-only, dan `autonomy.*` tetap tidak ada di whitelist REST (`agent_config_api.dart`) — LLM tidak punya jalur menaikkan otonomi dirinya.

### 2.3 Feed Events instan dari WebSocket — 🟡 → selesai

Sebelumnya: `AdminEventFeed` sudah WS-driven, tetapi tiap event hanya memicu refresh admin penuh (19 GET) ter-debounce; daftar events di halaman Events tidak ter-update instan. Kini `AdminEventFeed` menerima callback opsional `onEvent` (`admin_event_feed.dart`); `app_state` menggabungkan event WS langsung ke daftar events dengan dedupe sederhana (skip bila event terakhir type+timestamp identik). Komentar stale "polling" di `events_view.dart` dikoreksi (WS + debounce + reconnect backoff).

### 2.4 Kartu laporan otonom di Mission Control — 🟡 → selesai

Sebelumnya: event `report.ready` (docs/60) hanya terlihat di feed Events generik. Kini Mission Control menampilkan bagian **"Laporan otonom terbaru"** (maks 10 teratas) — `mission_control_view.dart` menerima `reports` opsional dari feed event. Jujur: `RuntimeEvent` hanya membawa `type` + `at` (tanpa payload), jadi kartu menampilkan waktu masuk, bukan isi laporan; isi lengkap tetap di log/Events/webhook (docs/60 §3).

## 3. Batasan yang sadar-tidak-diubah (jujur)

| Temuan audit | Keputusan | Alasan |
|---|---|---|
| TTS daemon (`/v1/voice/tts`) tidak dipakai GUI | **Tidak di-wiring** | GUI memakai TTS platform lokal (`flutter_tts`) yang bekerja offline tanpa daemon; endpoint daemon tetap tersedia bagi integrasi lain (headless/webhook). Menggabungkan keduanya butuh keputusan desain prioritas engine yang belum ada kebutuhannya. |
| Attachment picker web-only (`attachment_picker_stub.dart`) | **Tidak diubah** | Dukungan desktop butuh dependency file-picker baru (supply-chain + ukuran APK) — keputusan dependency bukan bug wiring. Fallback `@file:` tetap berfungsi jujur. |
| QA checklist perangkat nyata (docs/41 §3) | **Tetap manual** | Butuh perangkat fisik (mobile/desktop/voice) — tidak bisa diverifikasi dari sandbox; checklist tetap referensi operator. |
| Vision belum didukung runtime (docs/10 §4.3) | **Tidak diubah** | Fitur besar (pipeline multimodal + provider vision) — bukan perbaikan wiring; tetap terdokumentasi sebagai roadmap. |

## 4. Test

- `apps/agent_flutter/test/approvals_plans_test.dart` (BARU, 4 test): seksi plans render kartu+tombol dan callback keputusan; plans kosong → seksi tidak dirender; `onDecidePlan` null → seksi tidak dirender; waiting kosong + ada riwayat → teks kosong jujur.
- `apps/agent_flutter/test/admin_event_feed_test.dart` (+2 test): `onEvent` dipanggil instan per-event sebelum debounce; `onEvent` null tetap aman.
- `packages/tiko_runtime/test/security_snapshot_test.dart` (+assertions): snapshot memuat `autonomy.profile == 'off'`, `godmode == false`, `permission_mode_effective` string non-kosong, budget dalam rentang clamp.

## 5. Batasan verifikasi

Verifikasi lokal terbatas pada audit skrip (indeks docs, empty-catch, compileall, `bash -n`, `test_verify_deps.py`) dan keseimbangan brace — **tidak ada Dart/Flutter SDK di lingkungan pengembangan**, sehingga kompilasi/analisis ketat/test Flutter diverifikasi penuh di CI.
