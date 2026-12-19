# 114 — Konsistensi Ikon, Tabular Figures, Icon-Rail, Empty State

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Status: Implemented · Bahasa: Indonesia

Bagian 2 dari 2 eksekusi masukan tampilan (Des 2026).

## 1. Sapu konsistensi ikon

Keluarga **outlined** dominan (76 pemakaian). Ikon "bare" filled yang
bercampur diganti varian outlined setara (bentuk sama, stroke sama):
`add`, `close`, `search`, `check_circle`, `refresh`, `play_arrow`,
`link` → `_outlined` (37 call-site lib + 12 file tes). Tidak mengubah
semantik/ukuran mana pun.

## 2. Tabular figures untuk angka dinamis

`TikoTheme.mono` kini `FontFeature.tabularFigures()` — angka mono (token,
biaya, nilai runtime) tidak bergeser saat berubah. Ditambahkan juga pada
teks angka non-mono yang hidup: detik elapsed & ringkasan strip proses,
durasi tool di halaman Runs.

## 3. Icon-rail 72 px (rail collapse)

Rail desktop bisa diciutkan (tombol chevron di header sidebar) menjadi
ikon saja + tooltip + Semantics; daftar percakapan & pencarian
disembunyikan di mode ini (butuh lebar) — jujur, bukan disembunyikan
setengah-setengah. State tersimpan di `ui.railCollapsed` (settings),
default lebar. Tombol bentangkan di bawah rail.

## 4. Empty state Events mengajak aksi

Feed kosong kini menampilkan hint konteks (`eventsEmptyHint`) + tombol
"Buka Chat" — callback nyata dari app state (`_selectRoute(AppRoute.chat)`),
bukan tombol dekoratif. `StatusViews.empty` sudah mendukung `action`.

## Sengaja tidak diubah

- **Density toggle**: sudah ada (`ui.density` + wiring visualDensity
  global di app_state) — tidak diduplikasi.
- Animasi reorder/exit daftar: tetap tidak ada (prinsip docs/109).

## Verifikasi

- `flutter analyze`: 0 issue. `flutter test`: 672 passed (4 tes baru
  `ui_hierarchy_test.dart`: rail collapsed/expanded, CTA empty state,
  judul terlokalisasi).
- Key l10n baru: railCollapseTooltip, railExpandTooltip, eventsEmptyHint;
  generated tidak di-commit.
