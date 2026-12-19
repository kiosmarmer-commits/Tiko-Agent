# 113 — Hierarki Informasi Dashboard & Konsistensi Teks

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-16 · Status: Implemented · Bahasa: Indonesia

Bagian 1 dari 2 eksekusi masukan tampilan (Des 2026). Prinsip: struktur
mengikuti data nyata — tidak ada chart/pallete palsu, tidak ada animasi
dekoratif.

## 1. Kartu runtime dashboard: baris key-value

Blok teks mentah `provider: ...\nmemory: ...` diganti baris key-value
(`_KeyValueRow`): kunci API mono muted, nilai mono — kunci adalah nama
field status runtime (sengaja tidak dilokalisasi: itu identifier teknis,
bukan kata).

## 2. Health circuit jadi pill

Baris health routing (`github: healthy (2 fail)`) kini pill berwarna
dengan `StatusDot` — status open/healthy terbaca sekilas. Warna tetap
dari status nyata; transisi melunak (AnimatedContainer, docs/112).

## 3. Judul halaman terlokalisasi

`Events` dan `Tasks` hardcoded Inggris → `routeLabel(loc, …)` — sumber
tunggal yang sama dengan rail/bottom-bar/command palette (id: Peristiwa,
Tugas).

## 4. Header kolom kanban

`backlog (3)` mentah → label terlokalisasi (Belum dikerjakan / Dikerjakan
/ Selesai / Gagal) dengan warna identitas kolom (doing = aksen, done =
sukses, failed = danger, backlog = muted). Warna statis — identitas
kolom, bukan transisi status.

## Verifikasi

- `flutter analyze`: 0 issue. `flutter test`: 672 passed
  (4 tes baru `ui_hierarchy_test.dart`).
- Tes lama disesuaikan (header terlokalisasi; fallback locale id).
- Key l10n baru: kanbanBacklog/Doing/Done/Failed; generated tidak
  di-commit.
