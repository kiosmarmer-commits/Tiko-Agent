# 74 — UI/UX Pengguna Baru: Onboarding, Starter Kontekstual, Discoverability (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Implementasi temuan analisa UI/UX Tiko-Agent dibanding Hermes (dan pola
empty-state/onboarding produk AI modern) untuk **pengguna baru**: setiap
langkah pertama kini berakhir dengan aksi nyata, bukan teks penjelasan.

Prinsip yang dipatuhi: additive-only, golden-safe (semua UI baru kondisional
pada callback/flag yang tidak dikirim golden), fail-closed (non-TTY kembali
ke perilaku lama), tanpa dependensi baru, semua string lewat l10n (id/en).

## 2. Yang diimplementasikan

### P0-1 — Onboarding berakhir dengan "Kirim pesan pertama"

`apps/agent_flutter/lib/ui/onboarding_wizard.dart`:

- Param baru `onStartChat` pada `maybeShowOnboardingWizard`. Bila tersedia,
  langkah terakhir menampilkan CTA tonal `onboarding-first-message`
  (label `onboardingFirstMessage`) dan tombol `onboarding-shortcuts`
  (cheatsheet pintasan).
- CTA menandai onboarding selesai, menutup dialog, lalu memanggil
  `onStartChat(loc.onboardingIntroPrompt)`.
- Wiring di `app_state.dart` `_maybeShowOnboarding`: prompt intro ditulis ke
  `chat.drafts[sessionKey]` (prefill composer — mekanisme draft eksisting)
  dan route dipindah ke chat.

### P0-2 — Label sadar-demo + starter chip demo

- Tombol lewati langkah provider berlabel `onboardingProviderDemo` ("Lewati
  — coba tanpa API key (mode demo)") bila `caps.defaultProviderMock`.
- Starter prompt kontekstual di empty state chat: ChatPage param baru
  `extraStarterPrompts`; dihitung `_contextualStarters()` di `app_state.dart`
  dari `CapabilitySnapshot` — mode demo tanpa key, grup web/browser, memory,
  schedule/cron, fallback "apa yang bisa kamu lakukan"; maksimal 3 chip.

### P0-3 — Kartu "Mulai di sini" + default Simple mode

- Setting baru `ui.showStarterCard` (default `true`) di
  `settings_store.dart`; kartu `starter-card` di `dashboard_page.dart` dengan
  3 CTA (Buka Chat / Hubungkan provider AI / Pintasan & bantuan) + dismiss
  permanen (`btn-starter-dismiss` → simpan `showStarterCard: false`).
- Default `advancedMode` berubah `true` → `false`: pengguna baru melihat
  Simple mode (progressive disclosure GUI-P2-01); pengguna lama tidak
  terpengaruh karena nilai tersimpan di SharedPreferences.

### P0-4 — `tiko` tanpa argumen (CLI onboarding)

- Helper murni `bareInvocationDecision` di `apps/tiko/lib/tiko_cli.dart`
  (teruji di `test/tiko_cli_test.dart`).
- `bin/tiko.dart`: tanpa config + TTY → banner + `setup --interactive`;
  dengan config + TTY → usage + tips (`tiko settings`, `tiko help`,
  `tiko setup --interactive`) exit 0; **non-TTY → perilaku lama**
  (usage + exit 2) agar pipeline/CI tidak berubah.

### P1-5 — Lampiran file dari workspace (desktop)

- Tombol paperclip kedua di `_Composer` (`btn-attach-workspace`, hanya bila
  `onListWorkspace` tersedia) membuka `_WorkspaceAttachDialog`: ketik awalan
  path → daftar entri workspace via API listing yang sama dengan
  autocomplete `@file:` → pilih file → token `@file:<path>` disisipkan di
  posisi karet composer. Pipeline context-ref eksisting agentd yang
  memprosesnya; tanpa dependensi file-sistem (web-safe).

### P1-7 — Cheatsheet pintasan lebih mudah ditemukan

- Tombol `?` (`btn-shortcuts`) di header chat (bila `onOpenCheatsheet`
  tersedia) → `showShortcutCheatSheet`.
- Tombol di langkah akhir onboarding (P0-1) dan kartu dashboard (P0-3)
  mengarah ke cheatsheet yang sama.

## 3. Koreksi jujur atas rencana awal

| Item rencana | Keputusan | Alasan |
|---|---|---|
| P1-6 sinkronisasi menu settings CLI & GUI | Documentation-only | Keduanya sudah satu sumber kebenaran: file `agent.yaml` lewat `ConfigStore` + whitelist API; menu CLI (`tiko settings`) dan GUI menulis mekanisme yang sama |
| P1-8 PWA/offline web | Sudah implemented | `web/manifest.json`, `web/sw.js`, link di `web/index.html` sudah ada sebelumnya; tidak ada kode baru |
| P2-a hint perintah TUI | Sudah implemented | Banner `TuiSession` sudah menampilkan `/help bantuan · /settings konfigurasi · /quit keluar` (`bin/tiko.dart`) |

## 4. Polish tambahan (P2)

- Banner offline chat: tombol "Buka log" (`btn-banner-logs`, bila
  `onOpenLogs` tersedia) → route log — pengguna baru tahu ke mana melihat
  saat daemon tidak terjangkau. Sekaligus perbaikan z-order: banner kini
  dirender SETELAH daftar pesan dalam Stack — sebelumnya banner berada di
  bawah ListView sehingga tombol reconnect di banner tidak bisa disentuh
  (tap terserap scrollable); kini tombol banner berfungsi.
- Tooltip istilah otonomi: `_Pill` di `security_view.dart` menerima
  `tooltip` opsional; 4 pill kartu otonomi (profile, godmode, permission
  mode, report channel) memakai `tooltipAutonomy*`; judul "Laporan otonom
  terbaru" di `mission_control_view.dart` diberi `tooltipMissionReports`.

## 5. Pengujian

- `apps/agent_flutter/test/uiux_newuser_test.dart`: starter kontekstual,
  tombol log (ada/tidak ada callback), tombol cheatsheet, lampiran
  workspace (dialog → token `@file:`), CTA onboarding (dengan/tanpa
  `onStartChat`), kartu dashboard (render + dismiss + golden-safe default),
  persistensi `showStarterCard` dan default `advancedMode: false`.
- `apps/tiko/test/tiko_cli_test.dart`: tiga cabang `bareInvocationDecision`.
- Golden aman: golden hanya merender DesktopShell/Approval/Sessions/More/
  Teams — tidak ada yang mengirim callback baru; kartu dashboard default
  `showStarterCard: false` pada level widget.

## 6. Config/setting baru

| Setting | Default | Arti |
|---|---|---|
| `ui.showStarterCard` | `true` | Kartu "Mulai di sini" di dashboard; dimatikan permanen via dismiss |
| `ui.advancedMode` | `false` (sebelumnya `true`) | Simple mode untuk pengguna baru; pengguna lama mempertahankan nilai tersimpan |
