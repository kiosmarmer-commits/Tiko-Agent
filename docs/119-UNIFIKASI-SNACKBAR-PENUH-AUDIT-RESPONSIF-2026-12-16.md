# 119 — Unifikasi Penuh Snackbar Status (Sisa Call-Site) + Audit Responsif

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Area: `apps/agent_flutter` · Sifat: additive-only, tanpa perubahan perilaku fungsional

## Ringkasan

Melanjutkan docs/117: menyatukan **seluruh sisa call-site `showSnackBar` mentah**
(± 63 di 22 file) ke `showStatusSnack`, plus catatan audit layout responsif.

## Perubahan

### 1. `showStatusSnack` diperluas (backward-compatible)

Param opsional baru:
- `Key? key` — untuk call-site yang punya kontrak tes (agent_config_view:
  `agent-config-saved-live-snackbar`, `agent-config-error-snackbar`).
- `Duration? duration` — untuk toast singkat (salin file, URL tersalin: 1-2 detik).

### 2. Migrasi sisa call-site

Nilai `ok:` ditentukan dari semantik tiap pesan (sukses → token hijau, gagal/
tidak-ditemukan/gagal-kirim → token merah):

| File | Situs | Catatan |
|---|---|---|
| agent_config_view | 2 | key dipertahankan untuk tes |
| artifact_view | 1 | durasi 1 detik dipertahankan |
| backup_card | 4 | aksi retry jadi `actionLabel`/`onAction` |
| bot_manager_view | 2 | |
| channels_view | 1 | |
| estop_card | 1 | |
| graph_view | 2 | not-found → merah |
| hooks_view | 1 | |
| link_launcher_io | 1 | |
| mcp_marketplace_view | 6 | |
| memory_explorer_page | 1 | helper `_toast` |
| mission_board_view | 1 | |
| mission_control_view | 1 | |
| note_editor | 8 | |
| plugin_manager_view | 8 | |
| provider_manager_view | 4 | |
| skills_view | 2 | |
| teams_view | 1 | |
| training_view | 1 | helper `_toast` |
| pages/chat_page | 7 | |
| pages/shell_pages | 1 | |
| app_state | 11 | via `part of main.dart` |
| **Total** | **63** | |

Sekaligus dibersihkan lokal `messenger`/`okColor`/`failColor` yang kini tak
terpakai, dan diperbaiki guard `use_build_context_synchronously` di call-site
yang sebelumnya aman karena messenger pra-tangkap (`mounted` untuk State.context,
`context.mounted` untuk context parameter). Snackbar kini juga selalu
`hideCurrentSnackBar` — tidak mengantri di belakang snackbar lama.

Yang sengaja TIDAK diubah: `showResultSnack` (tetap dipakai untuk error dengan
retry di chat composer — docs/115-116) dan definisi helper di
`result_snack.dart`.

### 3. Audit layout responsif (tanpa perubahan — temuan sehat)

- Shell berganti Desktop/Mobile di `desktopBreakpoint` 1100 px
  (`MediaQuery.sizeOf`, app_state) — NavigationBar di sisi mobile.
- Grid kanban memakai `LayoutBuilder` + `wideGridBreakpoint` 720 px.
- Chat memakai `desktopBreakpoint` untuk layout dua kolom.
- Tidak ditemukan GridView/Row multi-kolom lain tanpa guard; audit statis
  tidak menemukan overflow konkret. Uji visual perangkat nyata tetap diluar
  jangkauan sandbox.

## Batasan yang jujur

- Nilai `ok:` untuk pesan netral (mis. "node tidak ditemukan") diputuskan
  sebagai merah (gagal) — jika ada yang merasa terlalu tegas, mudah diubah
  satu baris per situs.
- Perubahan murni mekanis pada pola feedback; tidak ada pesan yang diubah.

## Verifikasi

- `flutter analyze` (apps/agent_flutter): **No issues found!**
- `flutter test`: **682 tests passed** (termasuk tes agent_config yang
  bergantung pada key snackbar)
- `python3 scripts/audit_empty_catch.py .`: PASS
- `python3 scripts/audit_docs_index.py .`: PASS
