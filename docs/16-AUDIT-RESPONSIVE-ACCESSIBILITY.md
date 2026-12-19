# 16. Audit Responsive & Accessibility GUI

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


> **Historical snapshot — superseded for current implementation.** Audit ini
> merekam kondisi sebelumnya. Klaim warna status, semantics, serta cakupan
> retry bisa tidak berlaku lagi setelah PR #199. Gunakan [catatan audit
> GUI/CLI terbaru](17-AUDIT-GUI-CLI-UX-2026-11-26.md) untuk status source
> terkini. Tambahan Desember 2026: halaman Integrasi, kartu digest dashboard,
> syntax highlighting markdown, dan pencarian dalam sesi chat menambah surface
> GUI baru di luar snapshot ini; fitur tersebut mengikuti konvensi tema dan
> i18n yang sama. Checklist perangkat nyata di §2 (termasuk pembaca layar)
> tetap merupakan pekerjaan verifikasi yang belum dibuktikan.

Status saat dibuat: audit statis kode + komponen yang sudah diterapkan (Hermes S11).
Pengujian visual nyata di perangkat fisik masih perlu verifikasi manual — daftar
periksa tersedia di §2.

## 1. Yang sudah diterapkan

### 1.1 Shortcut keyboard global (Codex item 11)

Widget `GlobalShortcuts` (`apps/agent_flutter/lib/ui/global_shortcuts.dart`)
dipasang sebagai wrapper halaman home; setiap binding diduplikasi `control:`
dan `meta:` agar konsisten di Windows/Linux dan macOS:

| Shortcut | Aksi |
| --- | --- |
| Ctrl/Cmd + K, Ctrl/Cmd + P | Buka command palette |
| Ctrl/Cmd + N | Chat baru |
| Ctrl/Cmd + H | Buka halaman history |
| Ctrl/Cmd + Alt + ↑ / ↓ | Pindah session sebelumnya / berikutnya |
| Ctrl/Cmd + Enter (di composer) | Kirim pesan |
| Esc (global) | Tutup pratinjau artifact, lalu tutup inspector |

Catatan implementasi: `CallbackShortcuts` harus menjadi **induk** dari
`Focus(autofocus: true)` — bila urutannya dibalik, event tidak pernah sampai ke
binding. Esc ditangani global (bukan per-pane) agar aman terhadap dialog: fokus
di dalam dialog berada di luar subtree `GlobalShortcuts` sehingga Esc dialog
tetap bekerja normal.

### 1.2 Error/loading/empty state seragam (snapshot lama; lihat status terbaru di dokumen 17)

Komponen bersama `StatusViews`
(`apps/tiko_widgets/lib/src/status_views.dart`) dipakai di seluruh halaman:

- `StatusViews.errorBanner(context, message, {onRetry})` — banner dengan border
  merah, ikon, dan tombol "Coba lagi"; ditandai `Semantics(liveRegion: true)`
  sehingga screen reader membacakan error seketika.
- `StatusViews.loadingBanner(context, {label})` — indikator progres + label
  "Memuat…", juga `liveRegion`.
- `StatusViews.empty(context, message: , detail: , icon: , action: )` — tampilan
  kosong terpusat yang konsisten.

Diadopsi di `main.dart` dan 20+ view (`tasks`, `automation`, `runs`, `skills`,
`security`, `channels`, `events`, `hooks`, `logs`, `audit`, `surfaces`,
`artifact_view`, `chat_artifact_panel`, `plugin/provider/session-history`,
`memory*`, `multi_pane`, `note_chat_panel`). Penggantian bersifat mekanis; teks
pesan dipertahankan sehingga temuan test berbasis finder tetap valid.

### 1.3 Hover/focus/screen-reader aksi (snapshot lama; detail terbaru di dokumen 17)

- Seluruh `IconButton` aksi (refresh, close, search, delete) kini memiliki
  `tooltip:` eksplisit (label Bahasa Indonesia) — tooltip sekaligus menjadi
  label aksesibilitas untuk screen reader.
- StatusViews menggunakan token `Theme.of(context).colorScheme` dan `hintColor`,
  bukan warna hard-coded, sehingga mengikuti mode terang/gelap dan high
  contrast bila sistem menyediakannya.
- Struktur breakpoint lebar (`LayoutBuilder`): 900 px (main), 720 px
  (tasks/automation), 1100 px (artifact panel) — teks menggunakan `Expanded`
  dan wrapping, bukan ketinggian tetap, sehingga aman terhadap font scaling.

## 2. Daftar periksa verifikasi manual (perangkat nyata)

Audit visual berikut **belum** dapat dipastikan dari kode dan membutuhkan
perangkat/layar nyata (Codex item 12 sisa):

1. **Layar kecil (Android ≈ 360 dp):** layout mobile satu kolom, composer tetap
   dapat diketik, panel inspektur otomatis menutup.
2. **Tablet / browser sempit:** geser breakpoint 720/900/1100 px; panel artifact
   stack vs side-by-side.
3. **Font scaling** (Android: Settings → Display → Font size maksimal; iOS
   Dynamic Type): pastikan tidak ada teks terpotong banner/command palette.
4. **High contrast** (Windows: High contrast mode; Android: ekstra kontras):
   periksa banner error dan chip filter masih terbaca.
5. **Keyboard navigation murni** (Tab/Shift+Tab/arah): alur command palette →
   pilih session → kirim pesan → tutup panel tanpa mouse.
6. **Screen reader** (TalkBack/NVDA/VoiceOver): liveRegion error, label tooltip
   tombol ikon, dan urutan fokus composer.
7. **Zoom browser 200%** (web build): layout tetap dapat dioperasikan.

## 3. Langkah lanjut yang direkomendasikan

- Tambah `Semantics(header: true)` pada judul halaman bila halaman baru dibuat.
- Uji otomatis aksesibilitas (`semantics` golden test) untuk StatusViews.
- Pertimbangkan toggle ukuran font in-app yang membungkus `MediaQuery
  .textScalerOf`.

## 4. Pembaruan UI/UX hardening (Desember 2026 — PR vibe/uiux-hardening)

Pekerjaan lanjutan yang mengimplementasikan §3 dan menutup sebagian celah dari
analisis UI/UX. Semua tanpa dependency baru.

### 4.1 Yang sekarang sudah otomatis terverifikasi

1. **`Semantics(header: true)` pada judul `PageHeader`** — semua halaman yang
   memakai header bersama kini terstruktur untuk screen reader (§3 item 1).
   Test: `apps/agent_flutter/test/page_header_semantics_test.dart`
   (`tester.getSemantics` + `SemanticsFlag.header`).
2. **Toggle ukuran font in-app** (§3 item 3) — `AppSettings.textScale`
   (clamp 0.85–1.3, persist `ui.textScale`), SegmentedButton 4 opsi
   (Kecil/Normal/Besar/Sangat besar) di SettingsView, diterapkan global lewat
   `builder:` MaterialApp (`TextScaler.linear`). Test: roundtrip + clamp +
   interaksi UI di `apps/agent_flutter/test/settings_test.dart`.
3. **Text scaling 1.6 tanpa overflow** — asersi otomatis PageHeader dan
   SettingsView pada `TextScaler.linear(1.6)` di
   `apps/agent_flutter/test/text_scale_accessibility_test.dart`. Ini
   menggantikan verifikasi manual item §2.3 untuk dua komponen ini; item §2.3
   untuk command palette/banner lain tetap butuh perangkat nyata.
4. **Skeleton loading** — `StatusViews.skeletonList` (shimmer pure-Dart,
   hormat reduce-motion, liveRegion "Memuat…") dipakai halaman Tasks, Logs,
   dan Approvals menggantikan banner loading saat daftar dimuat. Test:
   `apps/tiko_widgets/test/skeleton_list_test.dart`.

### 4.2 Fitur UI/UX baru lain (di luar aksesibilitas)

- **Math minimal di markdown**: blok `$$…$$` (display, kotak monospace italic
  dengan scroll horizontal) dan inline `$…$` (gaya code, anti false-positive
  harga "$5 dan $10"). Bukan typeset LaTeX grafis — jujur dirender sebagai
  teks; fail-open. Test: `apps/tiko_widgets/test/markdown_math_test.dart`.
- **Streaming token di TUI**: host `tiko chat` (embedded) kini memasang
  `onTextDelta` — baris status menampilkan "menulis: <ekor 60 karakter>"
  selama turn berjalan.
- **PWA service worker**: `apps/agent_flutter/web/sw.js` (stale-while-revalidate
  untuk aset statis, network-only untuk `/v1/*` dan `/ws*`, network-first untuk
  navigasi) + registrasi best-effort di `index.html` (hanya https/localhost).
  Lihat [dokumen 10](10-WEB-UI.md).

### 4.3 Putusan yang terekam (jangan diulang tanpa alasan baru)

- **Golden pixel test TIDAK dibuat**: CI menjalankan `flutter test` di Linux,
  macOS, dan Windows — rendering font berbeda antar-OS membuat
  `matchesGoldenFile` flaky. Penggantinya: test semantics/assertion (§4.1).
- **Tetap butuh perangkat fisik (§2, belum dibuktikan)**: screen reader nyata
  (TalkBack/NVDA/VoiceOver), high contrast OS, keyboard-only penuh, zoom 200%,
  dan font scaling OS pada command palette/banner.
- **Deferred secara eksplisit**: RTL/bahasa ketiga, switcher multi-akun,
  render LaTeX grafis penuh (butuh dependency), push notification FCM.
