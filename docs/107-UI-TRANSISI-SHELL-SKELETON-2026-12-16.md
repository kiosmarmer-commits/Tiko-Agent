# 107 — Transisi Halaman Shell + Skeleton + Lipatan Sidebar Beranimasi

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Status: Implemented · Bahasa: Indonesia

Lanjutan laporan UI/UX (Grok, Des 2026) — bagian 1 dari 2: gerak halaman
dan feedback pemuatan. Semua additif, mengikuti token gerak `TikoMotion`
(theme.dart) dan hormat reduce motion.

## 1. Transisi antar halaman shell (`RouteFadeSwitcher`)

**Masalah**: `PageTransitionsTheme` (FadeForwards) hanya berlaku untuk
`Navigator.push`, bukan pergantian body shell — pindah Chat → Dashboard →
Settings terasa "flash" (swap instan).

**Solusi**: widget baru `ui/route_fade.dart` — `AnimatedSwitcher` fade +
slide 2% sebesar `TikoMotion.durationSm` (160 ms), dihubungkan di kedua
call-site body (`app_state.dart`, desktop & mobile) dengan kunci
`ValueKey(route)`. Reduce motion → `Duration.zero` (langsung tampil).

**Batasan jujur**: selama 160 ms transisi, halaman lama masih ada di tree
(menumpuk di Stack) — pola fade standar; interaksi halaman lama sudah tidak
diterima karena child aktif telah berganti.

## 2. Skeleton untuk halaman Lessons + perbaikan overflow skeleton

**Masalah**: `LessonsPage` masih memakai `CircularProgressIndicator`
layar-penuh — layout "melompat" saat data datar. Selain itu, ditemukan bug
pre-existing: `SkeletonListView` memakai `Column` polos sehingga baris
yang melebihi tinggi viewport (mis. 8 baris di panel pendek) memicu
RenderFlex overflow.

**Solusi**:
- `LessonsPage._body`: loading list kini `StatusViews.skeletonList(rows: 8)`
  (shimmer, Semantics "memuat", reduce motion → baris statis).
- `SkeletonListView` (tiko_widgets): kolom dibungkus
  `SingleChildScrollView(NeverScrollableScrollPhysics)` — non-interaktif,
  hanya mencegah overflow; pemakai lain (logs, tasks, artifacts,
  agent-config, surfaces) ikut aman.

## 3. Lipatan "Sistem" sidebar beranimasi

**Masalah**: ekspansi section "Sistem" di rel desktop render kondisional
(`if (toolsExpanded)`) — konten muncul/hilang seketika.

**Solusi**: `AnimatedSize` (`durationSm`, curve `easeOutCubic`) dengan
child kondisional. Sengaja **bukan** `AnimatedCrossFade` — itu tetap
membangun kedua anak di tree (konten terlipat tetap ter-find/ter-layout),
masalah yang sama yang dulu membuat `turn_progress_strip` memilih
`AnimatedSwitcher`. Reduce motion → durasi nol.

## Verifikasi

- `flutter analyze` (agent_flutter & tiko_widgets): 0 issue.
- `flutter test` agent_flutter: 647 passed (3 tes baru di
  `test/route_fade_test.dart`: transisi masuk, reduce-motion instan,
  ekspansi lipatan Sistem).
- `flutter test` tiko_widgets: 70 passed.
