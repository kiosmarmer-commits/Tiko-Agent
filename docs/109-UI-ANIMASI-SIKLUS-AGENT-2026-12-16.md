# 109 — Animasi Siklus Kerja Agent (Approval, Timer Tool, Board)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Status: Implemented · Bahasa: Indonesia

Bagian 1 dari 2 audit animasi saat agent bekerja (lanjutan audit UI/UX Des
2026). Prinsip anti-slop yang dipakai: animasi hanya untuk umpan balik
status, durasi dari `TikoMotion` (120–300 ms), ease-out, hormat
reduce-motion, tanpa glow/partikel/spring dekoratif.

## 1. Kartu approval masuk beranimasi + denyut shield

**Masalah**: kartu persetujuan (momen keputusan terpenting) muncul seketika
sebagai Container statis.

**Solusi**: entrance slide-up 6% + fade 200 ms (`_ApprovalEntrance`) dan
denyut halus opacity shield 1.0→0.55 (900 ms bolak-balik) selama menunggu
keputusan — menandai "perlu aksi anda" tanpa menggeser bobot
approve/deny. Reduce motion → kartu langsung tampil, shield statis.
Struktur anti-nudge dari docs riset sebelumnya tidak berubah.

## 2. Detik per-tool yang sedang berjalan

**Masalah**: durasi ms tool baru muncul setelah selesai — tool yang
menggantung 60 detik tidak bisa dibedakan dari yang normal.

**Solusi**: `ChatController._toolCallSince` (per callId, mendukung paralel)
mencatat waktu mulai dari frame `chat.toolStart`; strip menampilkan
`chatToolElapsed` (detik berjalan) di chip aktif. Tick memakai timer 1 detik
yang sudah ada (`_elapsedTick`), tanpa timer baru.

## 3. Hint "masih berjalan" untuk tool lama

Detail strip menampilkan `chatToolStillRunning` saat tool aktif > 10 detik —
sinyal jujur "berjalan normal vs hang" tanpa mengklaim output yang tidak
dikirim daemon (tail output butuh frame daemon baru — belum dibuat, sengaja
tidak dipalsukan).

## 4. Penutup turn: ikon hasil di ringkasan

ExpansionTile ringkasan turn kini punya ikon leading ✓ (sukses) / ✗ (error)
dengan morph fade+scale via `AnimatedSwitcher` (keyed `errCount > 0`) —
melengkapi loop umpan balik yang sebelumnya berhenti di angka.

## 5. Transisi status board (mission/swarm/teams)

**Masalah**: board polling (mission board/control, swarm) mengganti ikon dan
warna status antar poll secara seketika.

**Solusi**: widget `status_icon_transition.dart` — `StatusIconTransition`
(fade+scale keyed status) dipasang pada ikon status node/run swarm dan
ikon autopilot mission board; `_StatusChip` mission control kini
`AnimatedContainer` (warna pill melunak 150 ms). Sengaja TIDAK ada animasi
reorder daftar — mengaburkan perubahan data.

## Verifikasi

- `flutter analyze` (agent_flutter & tiko_widgets): 0 issue.
- `flutter test` agent_flutter: 655 passed (5 tes baru
  `agent_cycle_motion_test.dart`: entrance+fungsi kartu, reduce-motion,
  detik per-tool, hint 10 detik, transisi ikon status).
- `flutter test` tiko_widgets: 70 passed.
- Key l10n baru (`chatToolElapsed`, `chatToolStillRunning`,
  `chatTurnFinished`) di kedua arb; file generated di-regenerasi build
  (`generate: true`) dan tidak di-commit (churn versi generator).
