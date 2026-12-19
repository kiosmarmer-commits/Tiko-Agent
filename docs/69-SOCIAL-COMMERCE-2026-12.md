# 69 — Social-Commerce: Posting Multi-Platform, Inbox, Analytics, Kalender (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Kebutuhan perusahaan penjualan online: posting produk ke Facebook
(Marketplace/Pages), Instagram, TikTok, YouTube, X, LinkedIn, Pinterest,
Blogger, dan WordPress — plus inbox komentar, metrik engagement, dan
kalender terjadwal. Paket ini **additive-only dan default off**: tanpa
section `social:` di config, tidak ada tool social yang terdaftar —
perilaku runtime identik dengan sebelum docs/69.

## 1. Prinsip (konvensi repo tetap)

- **Default off dua lapis**: master `social.enabled` DAN per-platform
  `social.platforms.<name>.enabled`. Tool tidak terdaftar di registry
  bila master off.
- **Fail-closed**: tanpa kredensial → error jelas; tidak ada fallback
  diam-diam; request tidak pernah terkirim setengah jalan.
- **Kredensial hanya referensi**: token literal di file config ditolak.
  Jalur kredensial: (a) credential store via `oauth_connect`
  (provider `oauth:<connection>` / preset `social-<platform>`), atau
  (b) `env:VAR` (`token: env:VAR`). Token tidak pernah dikirim ke model
  atau tampil di hasil tool.
- **Egress + SSRF**: `egressCheck` per URL yang dikendalikan
  config/argumen; unduhan media user-supplied melewati `SsrfGuard`.
- **Tanpa dependensi baru**: transport `package:http` yang sudah ada,
  injectable untuk test deterministik tanpa jaringan.
- **Approval gate tetap**: `social_post` risk high, `social_inbox`
  reply medium, marketplace medium — Tirith/permission gate tetap
  berlaku; section `social:` sengaja TIDAK ada di whitelist config API
  (pola `autonomy:`) — LLM tidak bisa menyalakan paket ini sendiri.

## 2. Tool baru (semua `packages/agent_tools/lib/src/`)

| Tool | Fungsi | Platform |
|---|---|---|
| `social_post` | Posting konten + media via API resmi | wordpress, blogger, linkedin, x, pinterest, youtube, instagram, facebook_pages, tiktok |
| `social_inbox` | List komentar/mention (read-only) + reply | x, facebook_pages, instagram, youtube, wordpress, blogger, linkedin, tiktok (Comment Management, Business API), pinterest (per pin) |
| `social_analytics` | Metrik engagement read-only | facebook_pages, instagram (insights), x (metrics per tweet), youtube (statistics), pinterest (pin analytics), wordpress.com (stats) |
| `content_calendar` | Antrean konten + jadwal ISO8601 + status | agnostik platform (state JSON di workspace) |
| `social_marketplace_listing` | Draft listing Marketplace + checklist browser (TANPA eksekusi otomatis) | facebook_marketplace |

Endpoint per adapter mengikuti dokumentasi resmi provider (Desember 2026):

- **WordPress** — REST `/wp-json/wp/v2/posts` + `/media`; Application
  Password (`auth_scheme: basic`, nilai env `user:app_password`) atau
  bearer. `status` default `draft` (aman), `publish` eksplisit.
- **Blogger** — Blogger API v3 `posts.insert` (draft default).
- **LinkedIn** — UGC Posts `POST /v2/ugcPosts` (text share / ARTICLE
  via `link`). Unggah media (asset dua langkah) belum diimplementasi —
  error jujur, bukan silent skip.
- **X** — `POST /2/tweets` (OAuth2 user context) + upload media v1.1
  (`upload.twitter.com/1.1/media/upload.json`).
- **Pinterest** — `POST /v5/pins` (media wajib URL publik).
- **YouTube** — `videos.insert` `uploadType=multipart`
  (`part=snippet,status`); `privacy` public/unlisted/private.
- **Instagram** — Graph API dua langkah: `/{ig-user-id}/media` →
  `/media_publish`; media wajib URL publik (image_url/video_url, REELS
  untuk .mp4); butuh akun Business/Creator terhubung Facebook Page.
- **Facebook Pages** — `/{page-id}/feed` (text/link), `/photos` (url),
  `/videos` (file_url); token Page access token.
- **TikTok** — Content Posting API `content/init/` PULL_FROM_URL
  (video wajib URL publik). Jujur: client belum audited → posting
  berstatus SELF_ONLY sampai app review lolos.
- Sumber URL publik media (Pinterest/Instagram/YouTube/TikTok/Facebook):
  asset host internal (docs/80 §4) — upload via `POST /v1/assets`
  (opt-in `agent.assets`) menghasilkan URL deterministik
  `GET /v1/assets/<sha256>` yang bisa dipakai semua adapter di atas.

## 3. Facebook Marketplace — jujur soal batas

Marketplace **tidak punya API resmi** untuk listing. Tool
`social_marketplace_listing` HANYA menyusun draft terstruktur + checklist
eksekusi via tool browser yang sudah ada (`computer_use` /
`cloud_browser` / `cdp_browser`). Dua gerbang wajib (dua-duanya on):

```yaml
social:
  enabled: true
  marketplace_browser: true     # sadar tidak ada API resmi
  marketplace_ack_tos: true     # sadar otomatisasi bisa melanggar ToS Meta
```

Tool tidak pernah men-drive browser sendiri; publish tetap melewati
approval gate tool browser high-risk.

## 4. Config contoh (end-to-end)

```yaml
social:
  enabled: true
  platforms:
    wordpress:
      enabled: true
      api_base: https://blog.toko.example.com
      token: env:WP_APP_PASSWORD      # user:app_password
      auth_scheme: basic
    instagram:
      enabled: true
      connection: social-instagram    # token dari oauth_connect
      account_id: "1789xxxxxxxxxx"    # ig_user_id
    tiktok:
      enabled: true
      connection: social-tiktok
oauth:
  social:
    instagram:
      client_id: env:TIKO_FB_APP_ID
      client_secret: env:TIKO_FB_APP_SECRET
    tiktok:
      client_id: env:TIKO_TT_CLIENT
      client_secret: env:TIKO_TT_SECRET
```

Alur kerja commerce yang disarankan (semua tool sudah ada):

1. Katalog produk di xlsx (`xlsx_read`) → pilih item.
2. `image_generation` / `video_generation` buat aset → host publik via
   `upload_s3` (diperlukan Instagram/TikTok/Pinterest/FB).
3. `content_calendar add` untuk tiap platform + jadwal.
4. Cron/`schedule_tool` memanggil `content_calendar due` → `social_post`
   per item → `content_calendar mark posted|failed`.
5. `social_inbox list` berkala → balas (`reply`) atau eskalasi ke
   operator via gateway chat yang sudah ada.
6. `social_analytics` untuk laporan mingguan.

## 5. Batasan jujur

- Unakahiti client OAuth: scope posting (Meta `instagram_content_publish`,
  LinkedIn `w_member_social`, Pinterest `pins:write`, TikTok
  `video.publish`) butuh app review masing-masing provider sebelum
  dipakai akun publik — sampai itu, posting gagal dengan error API
  yang diteruskan apa adanya.
- Video LinkedIn belum didukung (multi-part + transcode) — gambar didukung penuh via asset registration dua langkah (`registerUpload` → PUT → post `shareMediaCategory: IMAGE`).
- Inbox TikTok memakai Comment Management API (Business API — butuh app approval; tanpa itu error API diteruskan apa adanya).
- Reply Pinterest dibuat sebagai komentar baru pada pin yang sama — API v5 tidak punya endpoint threaded reply publik (jujur).
- Analytics YouTube memakai `videos.statistics` (publik), bukan
  YouTube Analytics API privat.
- `social_marketplace_listing` tidak pernah mengeksekusi — draft +
  checklist saja, eksekusi manual/ber-approval.

## 6. Test

- `agent_tools/test/social_post_test.dart` — fail-closed (platform off,
  token tidak ada), limit teks, dry_run, adapter wordpress (media +
  basic auth), x (media + tweet), instagram (dua langkah), youtube
  (multipart), tiktok (privacy mapping), pinterest/linkedin menolak,
  blogger embed, facebook feed.
- `agent_tools/test/social_oauth_test.dart` — preset endpoint resmi,
  expand `social-<platform>`, penolakan literal secret, penggabungan
  scope.
- `agent_tools/test/social_inbox_test.dart` — list/reply X + FB,
  fail-closed, validasi reply.
- `agent_tools/test/social_analytics_test.dart` — gate, object_id
  wajib, GET youtube statistics.
- `agent_tools/test/content_calendar_test.dart` — add/due/mark/remove
  dengan clock injectable, validasi ISO8601.
- `agent_tools/test/social_marketplace_test.dart` — gerbang dua lapis,
  draft + checklist.
- `tiko_runtime/test/tiko_config_test.dart` — parsing section
  `social:` + `oauth.social`, default off.
