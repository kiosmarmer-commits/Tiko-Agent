# 41 — Implementasi Rekomendasi UI/UX (Desember 2026)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


> **Status:** tindak lanjut rekomendasi UI/UX pasca-PR #368/#369. Sepuluh
> rekomendasi diaudit terhadap kode terkini; yang sudah ada diverifikasi,
> yang belum diimplementasikan dan di-wiring penuh. Semua perubahan pada
> `apps/agent_flutter` kecuali disebutkan lain.

## 1. Pemetaan rekomendasi → status

| # | Rekomendasi | Status | Implementasi |
|---|---|---|---|
| R1 | Verifikasi perangkat nyata | **Checklist ditambahkan** (§3) — QA manual tetap diperlukan | dokumen ini |
| R2 | Auto-scroll pintar saat streaming | **Sudah ada, diverifikasi**: stick-to-bottom hanya saat dekat bottom (≤120px), pill lompat muncul saat >240px, hormati reduce-motion | `chat_page.dart` (`_followLatestMessage`, `btn-scroll-bottom`) |
| R3 | Empty state dengan suggestion chips | **Sudah ada, diverifikasi**: 6 starter prompt terlokalisasi, offline state terpisah | `chat_page.dart` (`_buildEmptyChat`, `_starterPrompt`) |
| R4 | Uji kontras light/high-contrast | **Ditambahkan**: golden light mode sudah ada sebelumnya; test densitas & persistensi preferensi ditambah | `test/uiux_studio_test.dart`; test kontras token menyusul di test/theme |
| R5 | Semantics pembaca layar | **Ditambahkan**: banner offline live-region; yang sudah ada: typing indicator live-region, approval card live-region, header semantics test | `chat_page.dart`, `approval_card.dart` |
| R6 | Approval flow lebih cepat | **Ditambahkan**: shortcut keyboard Y/N (approval teratas), long-press kartu → "Selalu izinkan tool di sesi ini" (auto-approve request berikutnya, scope sesi aplikasi, anti dobel-decide), tooltip approve/deny terlokalisasi | `shell_pages.dart` |
| R7 | Offline/error state yang jujur | **Ditambahkan**: banner offline live-region + tombol cek koneksi di atas daftar pesan (sebelumnya hanya di empty state); retry per pesan error sudah ada | `chat_page.dart` (`banner-chat-offline`) |
| R8 | Command palette menonjol | **Ditambahkan**: tombol ⌘K di header chat; slash-command help sudah ada (`btn-slash-help`, `showSlashCommandHelp`) | `chat_page.dart`, `app_state.dart` |
| R9 | Density mode | **Ditambahkan, full wiring**: setting `ui.density` (comfortable/compact) persisten, diterapkan global (visualDensity + tap target) di builder MaterialApp, diubah dari Studio UI atau command palette | `settings_store.dart`, `app_state.dart`, `uiux_studio.dart` |
| R10 | Katalog komponen internal | **Ditambahkan**: halaman "Studio UI" — swatch token warna, tipografi, komponen inti, kontrol density; dibuka dari command palette (Ctrl/Cmd+K → "Buka Studio UI") | `uiux_studio.dart` |

Yang sengaja **tidak** diubah (keputusan terdokumentasi): virtualisasi list
(docs/34 P2.7 — semua list bounded) dan animasi dekoratif baru (TikoMotion
120–300 ms sudah tepat).

## 2. Catatan implementasi

- **Label `UiuxLabels`** telah dimigrasi penuh ke ARB (lanjutan docs/34
  P0.1): class dihapus, semua label Studio UI/density/approval kini key
  `uiux*` di `app_id.arb`/`app_en.arb` (generated localizations ikut
  di-commit mengikuti pola repo). Halaman Studio UI memakai `locOf()`
  sehingga tetap merender tanpa delegates di test.
- **Golden test** tidak terpengaruh: layar ber-golden (DesktopShell,
  ApprovalsPage, SessionsPage, MorePage) tidak berubah visualnya —
  shortcut keyboard dan long-press tidak menggambar apa pun; tombol ⌘K
  hanya muncul di ChatPage; density default = render lama.
- **Scope izin sesi (R6)**: daftar tool yang diizinkan hidup di state
  halaman approval (sesi aplikasi, bukan persisten). Ini keputusan
  fail-closed: tutup aplikasi = izin hilang. Auto-approve hanya memanggil
  `onDecide` yang sama dengan tombol approve manual — kebijakan tetap di
  daemon.
- **Density (R9)** compact mempengaruhi `visualDensity` dan
  `materialTapTargetSize` global; teks tetap mengikuti `textScale`
  (pengaturan terpisah) agar tidak saling menimpa.

## 3. Checklist QA perangkat nyata (R1) — belum diverifikasi

Dijalankan manual sebelum rilis berikutnya; centang saat selesai.

- [ ] Android fisik: scroll chat dengan pesan panjang + streaming —
      pill lompat muncul, follow tidak menarik user ke bawah saat scroll up.
- [ ] Android fisik: composer tidak tertutup keyboard; safe area bottom.
- [ ] Android fisik: target sentuh ≥48dp pada density compact (approve/deny,
      chip, tombol kirim).
- [ ] Web mobile (ponsel): shell mobile, bottom bar, halaman More.
- [ ] TalkBack/VoiceOver: banner offline diumumkan (live region), kartu
      approval diumumkan, urutan fokus logis chat → composer.
- [ ] Desktop: Y/N approval berfungsa, Ctrl/Cmd+K membuka palette,
      "Buka Studio UI" & toggle density berfungsa, density compact tidak
      memecah layout multi-pane.
- [ ] Light mode + high contrast: banner offline & Studio UI terbaca.

## 4. Verifikasi otomatis

- `flutter analyze` + `flutter test` (CI ci.yml) mencakup test baru
  `test/uiux_studio_test.dart` (persistensi density, galeri + toggle
  ter-wiring, alur long-press selalu-izinkan).
