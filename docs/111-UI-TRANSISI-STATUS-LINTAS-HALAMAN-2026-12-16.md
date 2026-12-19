# 111 — Transisi Status Lintas Halaman (Audit UI/UX Bagian 1/2)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Status: Implemented · Bahasa: Indonesia

Bagian 1 dari 2 perbaikan hasil audit menyeluruh (33 route, ±25.700 baris
UI). Prinsip tetap: animasi hanya umpan balik status yang nyata, token
`TikoMotion`, hormat reduce-motion, tanpa stagger/glow/reorder.

## 1. Pill online/offline di header semua halaman

`PageHeader` — dot, warna pill, dan label kini `AnimatedContainer`/
`AnimatedSwitcher` 160 ms. Sebelumnya perubahan koneksi terjadi seketika
padahal pill tampil di seluruh 33 route.

## 2. Tombol refresh yang jujur (`RefreshIconButton`)

Widget baru: ikon crossfade → spinner kecil selama fetch. Dipasang di 31
call-site yang sudah punya flag loading (events, runs, tasks, skills, logs,
audit, security, dashboard, session history, bot, channels, automation,
hooks, tool hooks, training, provider, plugin, integrations, smart home,
surfaces, mission ×2, swarm, teams, research, memory, agent config,
lessons, artifact, multi-pane). Call-site tanpa flag loading dibiarkan
statis — tidak dipalsukan. Detail sheet surfaces mendapat flag `_loading`
nyata dari loadernya.

## 3. Badge halaman Runs

Badge RUNNING/DONE/ERROR (trailing) kini `AnimatedContainer` +
crossfade label — polling runs sebelumnya mengganti status seketika.
Paritas dengan mission/swarm (docs/109).

## 4. Ikon kategori event

Events feed: ikon per kategori dari `event.type` nyata — approval =
shield (warn), error/fail = error (danger), mcp = cable, tool = handyman,
lainnya bolt. Sebelumnya semua bolt sama.

## 5. Badge approval pending di rail & bottom-nav

Angka badge (desktop `_Sidebar._icon`, mobile `_navIcon`) crossfade saat
berubah; kehadiran/lenyapnya badge tetap seketika — kehadiran adalah
sinyal, bukan dekorasi.

## Verifikasi

- `flutter analyze` agent_flutter & tiko_widgets: 0 issue.
- `flutter test` agent_flutter: 664 passed (5 tes baru
  `ui_status_motion_test.dart`: pill crossfade, reduce-motion pill,
  RefreshIconButton spinner, ikon kategori event, badge rail).
- `flutter test` tiko_widgets: 70 passed.
- Tidak ada key l10n baru (tooltip memakai yang ada).
