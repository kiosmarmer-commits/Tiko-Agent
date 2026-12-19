# 112 — StatusDot, E-Stop, Wizard, Konsistensi Token (Audit UI/UX Bagian 2/2)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Status: Implemented · Bahasa: Indonesia

Bagian 2 dari 2 perbaikan hasil audit menyeluruh (P2+P3). Prinsip tetap:
animasi hanya umpan balik status nyata, token `TikoMotion`, hormat
reduce-motion.

## 1. `StatusDot` reusable di tiko_widgets

Widget dot status dengan transisi warna 160 ms (`MediaQuery.disableAnimationsOf`
→ Duration.zero). Dipasang pada dot per-grup `CapabilityStatusSection` —
snapshot kapabilitas yang berubah kini melunak, bukan melompat. Dot
accent-picker di settings & swatch uiux_studio sengaja TIDAK diubah —
itu pemilih warna, bukan indikator status.

## 2. Kartu E-Stop

Perubahan state keselamatan engaged↔released kini morph ikon
(verified↔report, fade+scale 200 ms) + warna teks/tombol melunak via
`AnimatedDefaultTextStyle`. Jelas terlihat, tanpa denyut dekoratif.

## 3. Onboarding wizard

Pergantian langkah crossfade (judul + konten, 160 ms) + dots progres
langkah (aktif memanjang 18 px via AnimatedContainer). Reduce motion →
Duration.zero.

## 4. Konsistensi token

- Dashboard: AnimatedSwitcher 180 ms raw → `TikoMotion.durationSm`; baris
  health circuit open↔healthy kini `AnimatedDefaultTextStyle`.
- Graph DAG: kamera 250 ms raw → `TikoMotion.durationLg`.

## Sengaja tidak diubah

- Swatch/kalender warna accent (bukan status).
- Kanban tasks & session history: tanpa animasi reorder/exit — konsisten
  prinsip docs/109 (reorder mengaburkan perubahan data).
- Snack copy artifact 1 dtk: durasi fungsional, bukan transisi status.

## Verifikasi

- `flutter analyze` agent_flutter & tiko_widgets: 0 issue.
- `flutter test` agent_flutter: 668 passed (4 tes baru
  `ui_statusdot_wizard_test.dart`: StatusDot transisi, dot kapabilitas,
  morph E-Stop, dots onboarding).
- `flutter test` tiko_widgets: 70 passed.
- Tanpa key l10n baru; generated l10n di-regenerasi build dan tidak
  di-commit.
