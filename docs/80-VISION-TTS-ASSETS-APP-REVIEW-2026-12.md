# 80 — Vision Runtime, TTS Daemon, Attachment Desktop, Asset Hosting, Checklist App Review (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Batch penutup gap "30% terakhir" dari audit docs/63 §2: verifikasi vision
runtime, status TTS daemon, implementasi pemilih lampiran desktop tanpa
dependency baru, asset host internal untuk URL publik media sosial, dan
checklist app review Meta/TikTok (proses eksternal di developer account).
Konvensi tetap: additive-only, fail-closed, opt-in default-off, tanpa
dependency baru, komentar/docs bahasa Indonesia.

## 1. Vision runtime — sudah ter-wiring; verifikasi + koreksi docs

Vision **bukan** gap kode — docs lama yang stale:

- Model: `ChatImage`/`ChatMessage.images` (`agent_core/lib/src/models.dart`).
- Runtime: `_attachImages` (`tiko_runtime_internals.dart`, penanda
  "A.4 — vision"): maks 4 gambar/turn, maks 4 MiB/gambar, hanya mime
  `image/*`, hanya byte raw; sisanya dilewati tanpa gagal turn. Dipanggil di
  awal turn chat untuk pesan user terakhir; sesi persisten tetap teks
  (transien per-turn).
- Provider serialization: 5 provider — `openai_compat` (content part
  `image_url` data URL), `anthropic_compat`, `gemini_compat`,
  `ollama_native`, `openai_responses`.
- Test lama: `packages/agent_providers/test/vision_providers_test.dart`
  (serialization) + test agent_core. Test baru: `vision_e2e_test.dart`
  (runtime) — fake OpenAI-compat server memverifikasi request memuat
  `image_url` base64, cap 4 gambar, skip > 4 MiB/mime non-image, dan turn
  teks murni tetap `content` string.

Koreksi docs: docs/10 §4.3 (baris "vision provider belum didukung runtime"
dihapus) dan docs/63 §2 (daftar batasan diperbarui).

## 2. TTS daemon — status end-to-end, keputusan GUI tetap

- Runtime: tool `tts_speak` terdaftar bila voice config on
  (`packages/tiko_runtime/lib/src/tts_speak_tool.dart`).
- Daemon: `GET /v1/voice/tts/providers` + `POST /v1/voice/tts`
  (`http_api.dart`, 501 fail-closed bila provider null) — headless/webhook
  bisa menyintesis audio tanpa GUI.
- GUI: sintesis daemon dicoba terlebih dahulu melalui `voice_service` dan
  `app_state`, dengan fallback `flutter_tts` platform lokal (docs/61 §41).
  Katalog provider daemon ditampilkan read-only pada Settings. Client API
  mendukung field opsional `voice`/`model` untuk integrasi, tetapi tidak ada
  kontrol provider yang hanya terlihat tanpa efek.
- Konfigurasi voice tetap opt-in (`voice.*` di agent.yaml).

## 3. Attachment desktop — dialog native tanpa dependency baru

Sebelumnya stub gagal jujur ("desktop tanpa plugin"). Kini:

- `apps/agent_flutter/lib/attachment_picker_desktop.dart` — memanggil dialog
  bawaan OS via `Process.run` (TANPA plugin/dependency baru):
  - macOS: `osascript -e 'POSIX path of (choose file with multiple
    selections allowed)'` — batal (error -128) → daftar kosong.
  - Windows: PowerShell `OpenFileDialog` (`Multiselect`) — `Add-Type
    System.Windows.Forms`.
  - Linux: `zenity --file-selection --multiple --separator=<newline>` —
    exit 1 + stdout kosong → batal.
  - Platform lain (mobile tanpa web) → `AttachmentPickerException` jujur,
    arahkan ke `@file:` (P3).
- Validasi identik dengan web dan daemon: 4 file/pesan, 2 MiB/file, mime
  allowlist — dipusatkan di `attachment_picker_model.dart`
  (`attachmentMaxFiles`, `attachmentMaxBytes`, `kAttachmentExtMime`,
  `attachmentMimeAllowed`, `attachmentMimeForName`,
  `PickedAttachment.fromBytes`).
- Conditional export (`attachment_picker.dart`): web (`dart.library.js_interop`)
  tetap menang di web; desktop (`dart.library.io`) aktif di desktop.
- Runner `Process.run` dapat disuntik → test deterministik tanpa dialog
  (`attachment_picker_desktop_test.dart`): parser per platform, batal, cap,
  file hilang, validasi model.

## 4. Asset host internal — URL publik untuk media sosial

Masalah (docs/69 §2): Pinterest/Instagram/YouTube/TikTok menuntut URL publik
untuk media; Tiko sebelumnya tidak punya cara menyajikan file sebagai URL.

### 4.1 Desain

- `AssetStore` (`packages/tiko_runtime/lib/src/asset_store.dart`): simpan di
  `<dataDir>/assets/<sha256-hex>.<ext>`; id = sha256 konten (hex 64) →
  dedup otomatis, URL tidak bisa ditebak tanpa konten; GET memverifikasi
  integritas (hash ulang; file yang diubah manual → 404, bukan byte asing).
- Mime allowlist ketat: image png/jpeg/gif/webp, video mp4/webm/mov, audio
  mp3/wav/m4a, application/pdf. Ukuran: `agent.assets_max_bytes`
  (default 25 MiB, sejalan docs/71 §2).
- Tidak ada fetch jaringan, tidak ada hapus via API, tidak ada listing —
  read-only serving byte yang pernah di-upload.

### 4.2 Config (opt-in, default off)

```yaml
agent:
  assets: true                       # default false — tanpa ini tidak ada upload/serving
  assets_public_base_url: "https://tiko.example.com"  # wajib untuk URL
  assets_max_bytes: 26214400         # opsional, default 25 MiB
```

### 4.3 Endpoint (provider injection, fail-closed 501 bila off)

| Method | Path | Catatan |
|---|---|---|
| POST | `/v1/assets` | Body JSON `{mime, data_base64, filename?}` → `{ok, id, url, mime, bytes, sha256}`; `ArgumentError`/`StateError` → 400; batas kasar gateway 64 MiB base64 sebelum decode |
| GET | `/v1/assets/<sha256-hex-64>` | **Publik (tanpa auth)** — satu-satunya jalur API tanpa auth selain static/health/webhook, karena API sosial men-fetch media tanpa kredensial operator; `Cache-Control: immutable` + `X-Content-Type-Options: nosniff`; id di luar pola hex → tidak menyentuh disk (404/401 fail-closed) |

Keamanan GET publik: id = sha256 konten (unguessable), mime allowlist,
read-only, fitur opt-in, dan URL tidak dibagikan ke publik kecuali operator
memakainya untuk posting. Bind daemon tetap disarankan loopback + reverse
proxy bila URL harus dijangkau internet.

### 4.4 Integrasi

- agentd: `assetUploadProvider` → `rt.saveAsset(...)`,
  `assetGetProvider` → `rt.readAsset(id)`; event `asset.saved`.
- Adapter sosial (docs/69 §2) kini punya sumber URL publik: upload aset →
  pakai `url` di payload `image_url`/`video_url`/`content_init`.
- GUI Files & outputs meminta konfirmasi sebelum mengunduh byte artifact
  melalui alur download yang ada, memvalidasi ekstensi terhadap allowlist yang
  sama, lalu memanggil `POST /v1/assets`; URL publik hanya ditampilkan setelah
  server mengembalikannya.
  Fitur ini opt-in pada daemon dan bukan klaim bahwa URL dapat diakses internet.
- Test: `asset_store_test.dart` (store), `assets_runtime_test.dart`
  (config knob + roundtrip runtime), parity `http_api_gui_parity_test.dart`
  (200/400/401/404/501 + GET tanpa auth).

## 5. Checklist app review Meta/TikTok (proses eksternal)

Bagian ini **bukan kode** — langkah manual di developer account. Status
saat ini: TikTok posting berstatus SELF_ONLY sampai app review lolos
(docs/69 §2); Meta/Instagram butuh akun Business/Creator + Facebook Page
terhubung.

### 5.1 TikTok Content Posting API

1. [ ] Pindahkan aplikasi dari sandbox ke produksi di TikTok for Developers.
2. [ ] Ajukan audit `video.publish` (Content Posting API): jelaskan use case
   posting terjadwal oleh pemilik akun (bukan scraping/engagement otomatis).
3. [ ] Sertakan demo video: alur `content/init/` PULL_FROM_URL dengan URL
   dari asset host internal (§4) — audit TikTok menilai cara pengambilan media.
4. [ ] Kebijakan privasi + terms of service URL publik wajib terisi.
5. [ ] Setelah lolos: posting status PUBLIC/unlisted sesuai approval; sebelum
   itu tool tetap SELF_ONLY (sudah fail-closed di kode).

### 5.2 Meta (Instagram + Facebook Pages)

1. [ ] Akun Instagram Business/Creator + Facebook Page terhubung.
2. [ ] App review Meta untuk permission `instagram_content_publish`,
   `pages_manage_posts`, `pages_read_engagement`.
3. [ ] Siapkan screencast: posting image via `/{ig-user-id}/media` →
   `/media_publish` dengan `image_url` dari asset host (§4).
4. [ ] Quota: Instagram Graph API punya batas 50 post/24 jam per akun —
   catat di runbook operator.
5. [ ] Business verification (dokumen legal) untuk permission lanjutan.

### 5.3 YouTube (data API sudah dipakai)

- [ ] Audit `videos.insert` (upload) bila belum; quota unit upload = 1600
  unit/video (default project 10.000/hari ≈ 6 upload/hari) — pertimbangkan
  request quota increase.

## 6. Batasan jujur

- GET aset publik berarti daemon harus dijangkau dari internet pada base URL
  yang disetel; jika hanya loopback, URL tidak akan fetch-able oleh API
  sosial (fail-jujur: upload tetap berhasil, posting akan gagal di sisi
  provider — bukan silent).
- Dialog desktop butuh tool OS terpasang (`zenity` di Linux; bawaan di
  macOS/Windows). Tidak ada → pesan jujur + jalur `@file:` tetap.
- App review (§5) tidak bisa diotomasi dari repo; checklist di atas hanya
  mempersiapkan bukti (URL asset host + screencast).
- GUI TTS mencoba daemon terlebih dahulu dengan fallback `flutter_tts`
  (docs/61 §41 dan docs/84 §4); katalog provider daemon ditampilkan
  read-only pada Settings.
