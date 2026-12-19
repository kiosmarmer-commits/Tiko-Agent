# 73 — Facebook Marketplace: Lanskap API & Implementasi Jalur A+B (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Riset (Desember 2026) + implementasi untuk perusahaan penjualan online:
apa yang benar-benar bisa otomatis di Facebook Marketplace, dan bagaimana
Tiko-Agent menempatkan dirinya secara legal.

## 1. Lanskap: tidak ada API publik posting Marketplace

Temuan lintas sumber konsisten (Meta docs, Spottable, RealtyAPI 2026,
autobook.io, dealervlo):

- **Tidak ada endpoint publik** untuk membuat listing Marketplace dari
  akun pribadi, membaca listing orang lain, atau mengirim pesan ke seller.
- Semua "auto-poster" komersial adalah **form-filler browser** di akun
  pribadi yang login — melanggar ToS, risiko checkpoint/CAPTCHA/lock
  permanen; penegakan Meta meningkat 2025–2026.
- Meta menghentikan dealer partner feed Marketplace (2021) dan listing
  kendaraan dari business Pages (30 Jan 2023).

Yang resmi ada (semuanya untuk **akun bisnis**):

| Jalur resmi | Untuk siapa | Bisa apa |
|---|---|---|
| Catalog API (`items_batch`) | Bisnis + Commerce Manager | Upload/update/hapus item katalog massal (maks 5000/batch) → terdistribusi ke Facebook Shop, Instagram Shop |
| Marketplace Approval API | Seller bisnis | Ajukan + cek status persetujuan Marketplace (gerbang, bukan pipeline listing) |
| Marketplace Partner Program (Item/Seller API) | Partner ter-approve | Distribusi inventory jasa iklan baris; review panjang (2–3 minggu/tahap) |
| Meta Content Library API | Peneliti ter-vetting | Bukan untuk aplikasi komersial |

## 2. Jalur A — `meta_catalog` (resmi, default off)

`packages/agent_tools/lib/src/meta_catalog.dart`, terdaftar hanya bila
`meta.catalog_token` (SecretRef `env:VAR`) terisi:

- **`items_batch`** — `POST {base}/{version}/{catalog_id}/items_batch`
  (`item_type` retail/vehicles/homes, `allow_upsert` default true,
  maks 5000 item; method per item `CREATE|UPDATE|DELETE`; DELETE hanya
  kirim `retailer_id`; harga diformat `"<angka> <CURRENCY>"`).
- **`approval_request`** — Marketplace Approval API:
  `POST {base}/{version}/{merchant_settings_id}` dengan field
  `onsite_commerce_merchant`.
- **`approval_status`** — `GET .../{merchant_settings_id}?fields=cta,
  setup_status` atau `GET .../{page_id}/shop_setup_status`.

Keamanan: egress check per-tool, token ter-redaksi dari semua
error/log, HTTP non-200 → status + snippet (fail-closed). Config:
`meta.catalog_token|catalog_base_url|catalog_version|catalog_id|
merchant_settings_id`.

## 3. Jalur B — `listing_draft` (semi-otomasi, default off)

`packages/agent_tools/lib/src/listing_draft.dart`, terdaftar hanya bila
`agent.listing_draft: true`. Murni lokal (tanpa jaringan, tanpa LLM,
deterministik): agent menyiapkan **paket listing lengkap** per platform —
judul ter-klamp per batas karakter, deskripsi ter-templat, hashtag,
harga, foto terurut, **checklist langkah manual**, dan **deep link**
form pembuatan listing; manusia mem-posting manual via tautan. Ini
memangkas 80% pekerjaan tanpa menyentuh ToS. Penjadwalan antrean
dipasangkan dengan tool `content_calendar` (due → posting manual → mark).

Platform (9): `facebook_marketplace` (judul 100/desk 5000), `instagram`
(2200), `tiktok` (2200), `youtube` (100/5000), `x` (280, intent post),
`linkedin` (3000, shareActive), `pinterest` (100/500), `blogger`,
`wordpress`. Aksi: `create|list|show|deep_link|mark|remove`. State di
workspace `.listing_draft/drafts.json`; id deterministik (clock
tersuntik + counter statik, pelajaran docs/72 dari `_seq` A-Mem).

## 4. Wiring & batasan

- `meta_catalog` butuh token + Commerce Manager milik operator — Tiko
  tidak bisa mem-bypass persetujuan partner Meta; untuk skala distributor
  iklan baris, jalurnya Marketplace Partner Program (di luar repo).
- `listing_draft` tidak pernah mem-posting otomatis: desainnya sengaja
  manusia-in-the-loop (kepatuhan). Read-only intel harga kompetitor via
  penyedia scraping pihak ketiga sengaja TIDAK diimplementasikan (risiko
  Meta Automated Data Collection Terms) — bila dibutuhkan, lewat
  `http_request` + allowlist egress milik operator, tanggungan operator.
