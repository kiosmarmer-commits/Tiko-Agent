---
name: test-driven-development
description: Siklus TDD ketat — tulis test yang gagal dulu, implementasi minimum untuk lulus, lalu refactor dengan test tetap hijau.
triggers: ["tdd", "test first", "tulis test dulu", "red green refactor", "uji dulu"]
tools: [shell, read_file, write_file]
version: 1
status: draft
---

## Tujuan

Mengubah perilaku kode lewat siklus TDD (parity superpowers:test-driven-development):
RED → GREEN → REFACTOR, mencegah implementasi tanpa bukti test.

## Kapan dipakai

- Menambah fitur atau memperbaiki bug dengan perilaku yang bisa dinyatakan sebagai test.
- User meminta "tulis test dulu", "pakai TDD", atau permintaan bug fix yang reproducible.

## Langkah

1. RED: tulis satu test terkecil yang menggambarkan perilaku target; jalankan dan
   pastikan GAGAL karena alasan yang benar (bukan error kompilasi/sintaks).
2. GREEN: tulis implementasi minimum yang membuat test lulus — jangan lebih.
3. REFACTOR: rapikan nama/duplikasi/struktur sambil menjaga semua test hijau.
4. Ulangi siklus untuk perilaku berikutnya; commit per siklus bila memungkinkan.

## Kegagalan umum

- Test "gagal" karena typo/compile error, bukan assertion → perbaiki dulu sampai
  gagalnya assertion yang benar.
- Menulis banyak test sekaligus → satu test per siklus.
- Menulis implementasi penuh sebelum test → mulai lagi dari RED.
