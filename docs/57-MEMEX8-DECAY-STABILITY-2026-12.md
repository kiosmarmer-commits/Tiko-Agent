# 57 — Stabilitas Numerik Decay Recency Memex8 (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## Ringkasan

Perbaikan bug numerik *time bomb* pada `Memex8MemoryProvider`
(`packages/agent_memory/lib/src/memex8_memory.dart`). Fungsi decay recency
`2^(-umur)` dihitung dengan deret Taylor `e^x` terpotong (23 suku). Untuk
usia besar, deret terpotong itu **divergen**: suku-sukunya membesar
(~±226 pada puncak) sebelum konvergen-dangsing, dan mulai
**umur ≈ 10,5435 half-life** jumlah parsialnya **berubah tanda menjadi
NEGATIF** — padahal nilai sejati `2^-10.54 ≈ 6.5e-4` (positif).

Akibat: skor rekaman lama = `match_score × decay ≤ 0` → terbuang oleh filter
`score > 0` → rekaman yang sudah di-evict ke arsip **hilang dari hasil
search**. Karena test memakai `createdAt` tetap (2026-12-01) vs jam dinding,
bug ini meledak secara alami pada **2026-12-11 pukul ~13:02 UTC** dan
menggagalkan CI (job `Dart analysis, tests and CLI smoke` +
`Termux/eco host simulation`, run 48795501037) secara permanen sampai
diperbaiki.

## Perbaikan

- `_halfLifeScale` kini memakai `math.exp(-halfLives * math.ln2)` dari
  `dart:math` — stabil secara numerik untuk semua usia, tanpa cancellasi
  katastropik. Fungsi Taylor `_pow2` dihapus (tidak dipakai tempat lain).
- Semantik skor tidak berubah: `match_score × 2^(-umur/half-life)`,
  `halfLives <= 0` tetap mengembalikan `1.0`.

## Test regresi

`packages/agent_memory/test/hermes_memory_plugins_test.dart` menambah test
deterministik **dengan injeksi `now`** (40 hari setelah `createdAt`) sehingga
tidak bergantung jam dinding: pada kode lama test ini gagal (skor negatif →
hasil kosong), pada kode baru lulus (`2^-40 ≈ 9e-13 > 0`).

## Batas yang jujur

- Underflow `double` (decay menjadi `0.0`) hanya terjadi pada usia
  > ~1074 half-life (~4,4 tahun dengan half-life default 24 jam) — di titik
  itu rekaman memang tidak relevan lagi secara desain.
- Presisi `double` lintas platform untuk `exp` dapat berbeda pada digit
  terjauh; tidak berpengaruh pada peringkat relatif hasil search.
