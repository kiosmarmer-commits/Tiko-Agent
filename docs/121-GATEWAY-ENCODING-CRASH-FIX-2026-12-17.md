# 121 — Perbaikan Crash Daemon: Encoding Latin-1 pada Response `text/*`

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12-17 · Area: `packages/agent_gateway` · Sifat: bugfix crash (prioritas tinggi), additive

## Ringkasan

Bug ditemukan saat debugging live daemon: `GET /v1/sessions/<id>/export`
**mematikan seluruh daemon** (unhandled exception → isolate API mati, 0 proses).

## Akar Masalah (rantai lengkap, terverifikasi empiris)

1. Handler export men-set `Content-Type: text/markdown` **tanpa charset** —
   Dart `HttpResponse` default encode **latin-1** bila charset absen
   (terverifikasi skrip kecil: `ContentType.json` + emoji = 200 OK;
   `text/markdown` + em dash = `Invalid argument (string): Contains invalid
   characters`).
2. Transkrip sesi berisi em dash (`—`) → `response.write()` melempar.
3. Exception dipantulkan utuh ke pesan error `_error(...)` (termasuk seluruh
   transkrip — kebocoran data).
4. `_json` untuk error response itu encode latin-1 lagi (encoding ter-cache)
   → lempar lagi → **unhandled exception di catch top-level `_handle`** →
   daemon mati total.

Dampak: satu request terautentikasi cukup untuk DoS daemon; seluruh sesi,
scheduler, dan channel ikut berhenti.

## Perbaikan (3 lapis, `http_api.dart`)

1. `_json` fail-open: write+close dibungkus try/catch; bila encode gagal,
   fallback respons ASCII-murni (`internal response encode error`) — server
   tidak mungkin mati oleh kegagalan encode respons.
2. Charset eksplisit `; charset=utf-8` pada export (`md`/`txt`/`json`) dan
   SSE `text/event-stream` — menghilangkan sumber masalah (latin-1 default).
3. `_error` membatasi pesan 500 karakter — pengecualian runtime tidak lagi
   memantulkan transkrip/payload besar ke klien (kebocoran data + memperbesar
   risiko encode).

## Uji Regresi

`packages/agent_gateway/test/http_api_encoding_crash_test.dart` (+2 kasus):
1. Export md ber-em dash → 200, isi utuh (charset utf-8).
2. Export yang melempar → error JSON terkirim (pesan < 510 char), lalu
   request berikutnya tetap 200 — daemon tetap hidup.

Hasil: 2/2 baru + 14/14 test http_api lama + 24/24 test integrasi
`apps/agentd/test` lulus; `dart analyze` file yang diubah bersih (1 info
`unnecessary_this` sudah ada sebelumnya di main).

## Batasan

- Fallback `_json` ASCII tidak bisa memuat detail error asli (hanya kode
  generik); detail tetap tercatat di log daemon lewat print handler yang ada.
- Pemindaian `text/*` lain di `http_api.dart`: hanya SSE yang menulis konten
  dinamis non-ASCII; `download`-endpoint menulis byte (aman).
