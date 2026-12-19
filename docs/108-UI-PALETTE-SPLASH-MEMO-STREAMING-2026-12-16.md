# 108 — Micro-Interaction Palette/Splash + Memo Markdown Streaming

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Status: Implemented · Bahasa: Indonesia

Lanjutan laporan UI/UX (Grok, Des 2026) — bagian 2 dari 2: polish
micro-interaction dan biaya render streaming. Semua additif.

## 1. Command palette beranimasi (fade + scale)

**Masalah**: palette Ctrl+K memakai `showDialog` default tanpa motion —
kontras dengan referensi Obsidian yang jadi acuannya.

**Solusi**: `showGeneralDialog` dengan transitionBuilder fade + scale dari
0.96 (curve `TikoMotion.easeOut`). Reduce motion (disableAnimations atau
platform Reduce Motion) → child langsung tampil tanpa transisi.

## 2. Splash hormat reduce motion

**Masalah**: `splashFactory: InkSparkle` di tema tidak otomatis berhenti
saat preferensi gerak minimal aktif — satu-satunya animasi yang lolos dari
audit `prefersReducedMotion`.

**Solusi**: fungsi `tikoSplashFor(bool reduceMotion)` di theme.dart —
`NoSplash` saat reduce motion, `InkSparkle` normal. Dipakai di `Theme
copyWith` builder MaterialApp (MediaQuery + accessibilityFeatures tersedia
di sana). Feedback tekan tidak hilang: highlight dan tap state tetap ada.

## 3. Enter keypad angka di composer

**Masalah**: composer chat hanya menangani `LogicalKeyboardKey.enter` —
Enter di keypad angka tidak submit.

**Solusi**: `numpadEnter` ditambahkan ke bindings `Shortcuts` (submit;
Shift+numpad Enter menyisipkan newline), konsisten dengan Enter utama.
Catatan: Enter/Shift+Enter/Ctrl/Cmd+Enter sudah terimplementasi sebelumnya
(docs audit awal keliru menandai ini sebagai celah — terverifikasi ada).

## 4. Memo parse markdown saat streaming

**Masalah**: `TikoMarkdownView` (stateless) mem-parse ulang seluruh teks
(`parseMarkdownBlocks`) di setiap build. Saat streaming jawaban, setiap
delta memicu rebuild semua pesan terlihat — pesan yang sudah stabil tetap
di-parse ulang per delta.

**Solusi**: jadi StatefulWidget dengan cache per-state `(text, query) →
blocks`. Pesan stabil tidak di-parse ulang; pesan yang sedang mengalir
tetap di-parse (teksnya berubah tiap delta). API publik tidak berubah,
golden aman.

**Batasan jujur**: ini memo sederhana per-widget-state, bukan parser
inkremental berbasis prefix — delta pesan aktif tetap full-parse. Bila
profiling `JankMonitor` (p95 > 34 ms saat stream panjang) menunjukkan
botleneck di `parseMarkdownBlocks`, langkah berikutnya adalah parser
inkremental segmen-stabil — sengaja tidak dilakukan sekarang tanpa data.

## Verifikasi

- `flutter analyze` (agent_flutter & tiko_widgets): 0 issue.
- `flutter test` agent_flutter: 650 passed (3 tes baru di
  `test/palette_motion_test.dart`: palette teranimasi & interaktif,
  reduce-motion instan, unit `tikoSplashFor`).
- `flutter test` tiko_widgets: 70 passed (memo tidak mengubah perilaku).
