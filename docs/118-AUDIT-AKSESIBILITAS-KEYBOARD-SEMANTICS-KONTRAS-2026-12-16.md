# 118 — Audit Aksesibilitas UI: Keyboard, Semantics, Kontras

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Area: `apps/agent_flutter` · Sifat: additive-only

## Ringkasan

Audit aksesibilitas menyeluruh: tooltip, semantics, kontras warna (WCAG), akses
keyboard, dan traversal fokus. Hasil diperiksa berbasis bukti (bukan asumsi),
termasuk temuan yang ternyata **false positive** dan tidak diubah.

## Hasil audit

### Yang sudah OK (tidak diubah)

- **Tooltip**: seluruh 100+ IconButton terverifikasi punya label — baik via
  properti `tooltip:` bawaan IconButton maupun dibungkus `Tooltip` eksplisit.
  Temuan awal "ada yang tanpa tooltip" dari heuristik kasar ternyata false
  positive (`note_chat_panel` dibungkus Tooltip; `refresh_icon_button`
  menerima tooltip sebagai parameter).
- **Kontras**: seluruh pasangan token teks-vs-latar dihitung WCAG relatif
  luminance — semuanya lolos AA (≥ 4.5): muted 7.49 (dark)/4.71 (light),
  accent 10.57, warn 9.61/4.73, danger 6.33/5.19, success 7.39/4.63,
  info 6.31. Desain token tema sejak awal sudah sehat.
- **Keyboard global**: `GlobalShortcuts` (palette, chat baru, escape,
  cheat-sheet) dan `CallbackShortcuts` di command palette sudah ada.
- **Traversal fokus**: urutan bawaan Flutter (urutan widget) sudah wajar;
  tidak ada kasus fokus "terjebak" yang ditemukan. `FocusTraversalGroup`
  eksplisit sengaja tidak ditambah (belum ada bukti masalah; menambahnya
  massal hanya churn).

### Celah yang diperbaiki

1. **`tool_output_tail.dart` — teks lipat tidak bisa diakses keyboard.**
   `GestureDetector` tidak menerima fokus; pengguna keyboard tidak punya cara
   membuka ekor output tool. Kini dibungkus `FocusableActionDetector` dengan
   `ActivateIntent` (Enter/Spasi), kursor klik, dan sorot fokus tipis token
   aksen (menghormati pola anti-slop: hanya tampil saat navigasi keyboard).
2. **`note_editor.dart` — tombol tutup tab tanpa label dan target 14 px.**
   `GestureDetector` ikon close tanpa tooltip/semantics; target sentuh di bawah
   minimum. Kini: `Tooltip` + `Semantics(button)` + padding yang memperluas
   area sentuh. Key l10n baru `closeTabTooltip` (en/id).
3. **`capability_status_view.dart` — blok kosong tanpa konteks.**
   Snapshot ada tapi `groups` kosong sebelumnya merender kolom tanpa isi.
   Kini pesan muted `capabilityNoGroups` (en/id).

### Batasan yang jujur

- **Graph canvas (`graph_view`)**: interaksi node (hover/tap/pan/zoom) tidak
  diberi padanan keyboard — navigasi keyboard untuk canvas grafik dengan
  LOD/pan membutuhkan desain interaksi tersendiri (focus ring per node +
  navigasi panah), di luar lingkup audit ini. Terbuka sebagai kerjaan lanjutan.
- Audit statis + tes widget; tidak ada audit screen reader live (TalkBack/
  VoiceOver) di perangkat fisik.

## Verifikasi

- `flutter analyze` (apps/agent_flutter): **No issues found!**
- `flutter test`: **682 tests passed** (termasuk 1 tes baru: aktivasi
  keyboard ToolOutputTail — Enter membuka penuh)
- `python3 scripts/audit_empty_catch.py .`: PASS
- `python3 scripts/audit_docs_index.py .`: PASS
