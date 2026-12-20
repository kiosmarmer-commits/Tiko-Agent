# 05 — Scheduler, Gateway dan API

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.

## Status HEAD — audit 2026-12-19

Semantik delivery tetap **at-least-once**, bukan exactly-once. Retry, acknowledgement, dan idempotency key tidak menghapus kemungkinan duplikasi setelah crash di antara penerimaan gateway dan pencatatan ack. Dead-letter queue **sudah ada** (docs/128): payload delivery gagal permanen dipertahankan durabel dengan endpoint inspeksi/replay/discard, dan halaman **Automations** Flutter menyediakan kontrol operator dengan konfirmasi (docs/132); exactly-once end-to-end tetap tidak diklaim tanpa sink transaksional. Lihat [status gap](63-STATUS-GAP.md#2-batasan-yang-masih-terbuka).


> **Catatan status:** dokumen ini adalah panduan scheduler, gateway, dan API. Source dan test pada commit `73bbec5` adalah kontrak implementasi; status CI harus dibaca dari GitHub Actions.

**Snapshot:** `73bbec5` (20 November 2026).

## 1. Scheduler dan job store

`agent_scheduler` memiliki cron parser, `JobStore`, tick loop dan delivery pipeline. `TikoRuntime.startScheduler()` membangun scheduler bersama; `agentd` menyuplai delivery handler yang hanya mengirim ke gateway dengan channel yang sama dengan job.

Default scheduler pada source: tick setiap **20 detik**, delivery timeout **30 detik**, maksimal **5 delivery attempts**, backoff `[20 detik, 1 menit, 5 menit, 15 menit, 1 jam]`.

### Delivery acknowledgement

Ketika giliran agent sukses, output dimasukkan lebih dulu ke state delivery durabel di `jobs.json`. Scheduler mengklaim delivery (attempt dicatat sebelum send), menunggu gateway meng-ack dengan selesainya `send`, lalu menandai delivered. Kegagalan/timeout di-retry tanpa menjalankan ulang giliran agent. Setelah batas upaya, state menjadi failed permanen dan event `job.delivery_failed` dicatat.

Semantik ini **at-least-once**, bukan exactly-once: crash setelah gateway menerima pesan tetapi sebelum ack tersimpan dapat menghasilkan duplikasi saat replay. Delivery gagal permanen kini mendarat di dead-letter queue durabel (payload + runId dipertahankan) dengan replay memakai runId/idempotency key yang sama — lihat docs/128. Jika tidak ada gateway sink yang cocok, host mempertahankan hasil pada session dan melakukan local ack; hasil tidak dikirim ke gateway lain.

## 2. Zona waktu cron

`agent_scheduler` menggunakan package `timezone` melalui adapter `Tz` untuk nama IANA, misalnya `Asia/Jakarta`, `Europe/Berlin`, `America/New_York`. Waktu dinding diubah ke/dari UTC; DST dihitung dari tzdata versi dependency.

Konvensi saat DST:

- Gap spring-forward dinormalisasi maju oleh `TZDateTime` ke instant valid.
- Fold fall-back memilih kemunculan pertama (at-most-once per tanggal lokal).
- Offset legacy seperti `WIB`, `WITA`, dan `+09` tetap didukung untuk kompatibilitas.

Aturan zona masa depan mengikuti versi data tzdata yang dibawa package `timezone`; pembaruan aturan IANA perlu dependency update dan test.

## 3. Gateway/channel yang tersedia

`agentd` mengaktifkan gateway berdasarkan variabel environment:

| Channel | Aktivasi utama | Catatan |
|---|---|---|
| CLI | proses `tiko`/`agentd --cli` dan terminal | Konfirmasi dapat ditampilkan pada terminal interaktif |
| HTTP/WebSocket + Web UI | `--api`, `--ui`, `API_TOKEN`, atau `AGENT_UI=1` | Default bind `127.0.0.1`, port config default 8787 |
| Telegram | `--telegram` atau `TG_TOKEN` | `TG_ALLOW` wajib berisi ID numerik allowlisted; opsional STT `WHISPER_BIN`/`STT_API_KEY` |
| Discord | `DISCORD_WEBHOOK` atau `DISCORD_BOT_TOKEN` | `DISCORD_ALLOW` untuk ID allowlist; `DISCORD_APP_ID` untuk slash setup; slash register kecuali `DISCORD_SLASH=0` |
| Email (SMTP + IMAP inbound) | `EMAIL_FROM` | Outbound: `SMTP_HOST`, `SMTP_PORT`, `EMAIL_ALLOW`, `EMAIL_TO`, `SMTP_STARTTLS`, `SMTP_USER`, `SMTP_PASS`. Inbound (ter-wire di agentd): `IMAP_HOST` + `IMAP_USER`, `IMAP_PASSWORD`, `IMAP_ALLOW` (wajib — allowlist kosong = daemon menolak start), opsional `IMAP_PORT` (default 993) dan `IMAP_POLL_SEC` (default 60); TLS-only, fail-closed |
| WhatsApp webhook | `WHATSAPP_PHONE_NUMBER_ID`, `WHATSAPP_ACCESS_TOKEN`, `WHATSAPP_VERIFY_TOKEN`, `WHATSAPP_APP_SECRET` harus lengkap | Inbound melalui endpoint webhook; signature Meta diverifikasi |
| Slack webhook | `SLACK_SIGNING_SECRET` + `SLACK_WEBHOOK_URL` atau `SLACK_BOT_TOKEN` | Signature inbound diverifikasi; outbound memakai webhook/bot sesuai konfigurasi |
| LINE webhook | `LINE_CHANNEL_ACCESS_TOKEN` + `LINE_CHANNEL_SECRET` | `POST /webhooks/line`; signature diverifikasi dan balasan inbound memakai reply token LINE |

Ketersediaan kode gateway bukan bukti akun/platform nyata telah diuji. Credentials/allowlist/endpoint harus disediakan pengguna.

## 3b. Moderasi chat (moderator dua lapis)

Gateway Telegram mendukung moderator chat opsional (`ChatModerator`, agent_gateway) yang dipasang **sebelum** filter allowlist — pesan dari anggota grup non-allowlist ikut diperiksa; user allowlist (operator) dikecualikan. Pesan berlabel non-ok tidak pernah masuk antrean inbound.

- **Lapis 1 (deterministik)**: flood per `chat|user` (window 10 detik, maks 5 pesan), link-spam (> `maxLinks`), banned words (word-boundary, case-insensitive → toxic), caps ratio >80% (huruf >20) → warn, repeated char `(.)\1{9,}` → spam.
- **Lapis 2 (classifier LLM opsional)**: diinjeksi host; label lebih buruk menang; **dilewati** bila lapis 1 sudah spam/toxic (hemat panggilan); gagal → fail-soft dengan note.
- **Policy fail-closed**: `deleteAndWarn` HANYA bila label ∈ {spam, toxic} DAN chatId ada dalam daftar auto-delete; selain itu `escalate` (hanya catat ledger).
- **Ledger**: JSONL append-only di `$dataDir/moderation_ledger.jsonl`; hanya keputusan non-ok yang dicatat; baris korup dilompati saat dibaca; `recent(limit)` dan `digest(window 24 jam)` tersedia.

Env agentd:

| Env | Arti |
|---|---|
| `TIKO_MOD_ENABLED` | `true` mengaktifkan moderator (default off) |
| `TIKO_MOD_BANNED_WORDS` | Daftar kata terlarang dipisah koma |
| `TIKO_MOD_MAX_LINKS` | Batas link per pesan (clamp 0..20, default 3) |
| `TIKO_MOD_AUTO_DELETE_CHATS` | Daftar chatId dipisah koma; kosong = hanya catat, tanpa hapus |

Aksi `deleteMessage`/`sendMessage` bersifat best-effort (kegagalan API tidak menghentikan pemrosesan update).

## 3c. Webhook inbound universal (`/webhooks/custom/{id}`)

Endpoint generik untuk layanan eksternal non-platform (GitHub, GitLab,
Stripe, monitoring, IoT) — melengkapi webhook platform-specific (§3) dan
REST `/v1/messages`. Aktif tanpa gateway platform sekalipun; konfigurasi
per-endpoint di `$dataDir/webhooks_in.json`:

```json
{
  "webhooks": [
    {"id": "github", "secret": "minimal-16-karakter", "mode": "session", "target": "ops-main"},
    {"id": "deploy", "secret": "...", "mode": "job", "target": "<job-id>"},
    {"id": "iot", "secret": "...", "mode": "event", "target": "sensor"}
  ]
}
```

- **Auth fail-closed** — HMAC-SHA256 (`x-tiko-signature: sha256=<hex>`
  atas raw body, secret sebagai key) ATAU secret mentah di header
  `x-webhook-secret`; perbandingan constant-time; tanpa header → 401.
- **Mode routing** — `session`: payload (`text`/`message`, fallback dump
  JSON, cap 16.000 karakter) diinjeksi sebagai pesan channel `webhook` ke
  sessionKey `target` (kosong → `webhook:<id>`); `job`: run-now job
  `target` (404 bila tidak ada); `event`: emit `webhook.custom.<target|id>`
  ke event bus (dapat dikonsumsi hooks/outbound webhook).
- **Batas** — body maks 256 KB (413), wajib POST (405), payload wajib
  objek JSON (400), id slug `[A-Za-z0-9_-]{1,64}`; entri konfigurasi tidak
  valid dilewati (fail-soft dengan catatan di stdout agentd); dispatch
  never-raises (500 terstruktur).
- Endpoint tidak tersedia bila `webhooks_in.json` tidak ada atau kosong
  (404) — permukaan serangan nol saat tidak dipakai.

## 3d. Webhook GitHub (`/webhooks/github`)

Endpoint khusus GitHub untuk delivery webhook resmi (lebih kaya daripada
route generik §3c): verifikasi HMAC-SHA256 standar GitHub pada header
`x-hub-signature-256: sha256=<hex>` atas raw body dengan webhook secret
(constant-time, fail-closed), plus ringkasan pesan deterministik per event.

- **Aktivasi** — env `GITHUB_WEBHOOK_SECRET` (≥16 karakter) di agentd;
  tanpa env endpoint menolak delivery (403, permukaan serangan nol).
- **Event** — `ping` dijawab 200 tanpa delivering; `push`, `pull_request`,
  `issues`, `issue_comment`, `star`, `workflow_run` punya ringkasan
  khusus; event lain tetap diantar dengan ringkasan generik (tidak pernah
  dibuang diam-diam).
- **Routing** — pesan diinjeksi ke pipeline agent via channel `webhook`,
  userKey `github`, sessionKey `github` (default); event bebas-konten
  `github.webhook.<event>` dipublikasikan ke event bus.
- **Batas** — body maks 256 KB (413), wajib POST (405), payload wajib
  objek JSON (400), dispatch never-raises (500 terstruktur).
- **Tool pendukung** — `github_read` / `github_comment` (docs/03) untuk
  aksi lanjutan atas issue/PR; token env `GITHUB_TOKEN`/`GH_TOKEN`.

## 4. HTTP API

API menggunakan Bearer token pada endpoint admin/operasional. `/health` dikecualikan dari autentikasi. Route source yang tersedia:

| Method | Path | Kegunaan |
|---|---|---|
| GET | `/health` | Liveness tanpa token |
| GET | `/v1/status` | Status runtime |
| GET | `/v1/sessions` | Daftar sesi |
| GET | `/v1/doctor` | Diagnostik runtime |
| GET | `/v1/capabilities` | Kapabilitas/config host |
| GET | `/v1/events` | Recent events |
| GET | `/v1/approvals` | Daftar approvals |
| POST | `/v1/approvals/{id}` | Setujui/tolak approval pending |
| POST | `/v1/messages` | Kirim pesan ke agent; memiliki bounded idempotency cache |
| GET/upgrade | `/v1/stream` | WebSocket event dan chat stream |
| GET | `/v1/memories` | Daftar memory facts |
| DELETE | `/v1/memories/{id}` | Hapus memory |
| POST | `/v1/shutdown` | Shutdown terautentikasi |
| GET/POST | `/v1/jobs` | Automation/cron CRUD (list + create; `bot`/`team` opsional untuk binding bot pelaksana atau orkestra swarm terjadwal — F15/F16) |
| PATCH/DELETE | `/v1/jobs/{id}` | Update parsial (termasuk `paused`, `skill`, `bot`/`team` + clear via null) / hapus job |
| POST | `/v1/jobs/{id}/run\|pause\|resume` | Run-now, pause/resume (Hermes-parity P2) |
| POST | `/v1/chat/completions` | Endpoint OpenAI-compat (Hermes-parity P4): non-stream + SSE, auth sama seperti `/v1` lain |
| GET/POST | `/v1/teams` | Daftar/simpan tim bot orkestra (Fase C) |
| GET/PUT/DELETE | `/v1/teams/{id}` | Detail, update, hapus tim tersimpan |
| GET | `/v1/teams/runs` | Laporan run orkestra terbaru (`data/teams/runs/`) |
| POST | `/v1/teams/run` | Jalankan orkestra tim (goal wajib; sinkron — progress via `/v1/stream` event `team.*`) |
| GET | `/v1/teams/runs/live` + POST `/v1/teams/runs/cancel` | Mission Control: snapshot run hidup + cancel kooperatif (S16) |
| GET/POST/PATCH/DELETE | `/v1/skills[/{slug}/...]` | CRUD skill + `feedback/evaluate/approve/rollback/history/metrics` + Skills Hub install/uninstall |
| GET | `/v1/plugins` + POST `/v1/plugins/consent` | Plugin registry + consent; snapshot hook rules/stats di `hooks` |
| GET/POST/PATCH/DELETE | `/v1/hooks[/{n}]` + POST `/v1/hooks/test` | Event hooks CRUD live (Hermes-parity P1) |
| GET | `/v1/integrations` | Status integrasi (GUI-P0): webhook GitHub (aktif + route + env), webhook inbound (id/mode/target + secret masked), ringkasan watchlist feed |
| GET/POST | `/v1/feeds` + DELETE `/v1/feeds/{id}` + POST `/v1/feeds/{id}/check` | Watchlist feed RSS/Atom (GUI-P0): persist `$dataDir/feeds_watch.json` (id = md5 hex url, maks 100); check-now fetch+parse+dedupe via tool `feed_check` dengan state `.feed_state/` runtime |
| GET | `/v1/digest` | Digest harian deterministik F5 (kanban + riset + kesehatan scheduler + moderasi 24 jam) untuk card dashboard GUI |
| GET/POST | `/v1/bots` + `/v1/bots/{id}` + `/v1/bots/bindings` | Bot manager (create/update/share/owner; create `paused` opsional — F15) |
| GET | `/v1/swarm/snapshot` | Snapshot status run swarm (baca file `data/swarm/snapshot.json`, F15) |
| GET/POST/PATCH/DELETE | `/v1/tasks` | Kanban tasks |
| POST | `/v1/mission/scan` | Pemicu mission scan: usulkan kartu misi dari sinyal gagal nyata (F21; dulu hanya tool/CLI) |
| POST | `/v1/mission/execute` | Mission executor: klaim + kerjakan satu kartu misi backlog otonom (F17; `card_id` opsional) |
| GET | `/v1/mission/autopilot` | Snapshot status mission autopilot (F19; 501 tanpa engine) |
| POST | `/v1/mission/autopilot/pause` + `/resume` | Jeda/lanjutkan loop mission autopilot (F19; 501 tanpa engine) |
| GET | `/v1/mission/retention` | Entri kebijakan retensi sinyal misi (F20; 501 tanpa provider) |
| POST | `/v1/mission/retention/reset` | Reset kebijakan retensi — satu kunci atau semua (F20; `key` opsional) |
| GET | `/v1/audit`, `/v1/logs[/{id}]` | Audit trail dan log observability |
| GET | `/v1/artifacts` + `/v1/artifacts/read\|diff\|download\|publish` | Artifact panel: baca, diff vs `.bak`, download, publish/share |
| GET/POST/DELETE | `/v1/surfaces[/{id}]` + `/v1/surfaces/catalogs` | A2UI surface store + katalog chart |
| POST | `/v1/ui/actions` | Aksi tombol/input surface (anti-replay host) |
| GET | `/v1/runs` | Snapshot run turn + blok biaya/token (F7.2) |
| GET/POST | `/v1/research/run[s]` | Riset: mulai run + daftar/detail laporan |
| GET/POST/PATCH/DELETE | `/v1/smart-home[/devices...][/automations...]` | Smart home REST + approval + automasi perangkat (F6.1, docs/131) |
| GET/POST | `/v1/training[/consent\|build\|induce\|unlearn]` | Dataset training lokal (T0–T5, opt-in) |
| GET | `/v1/security` | Snapshot konfig keamanan |
| GET/POST/PATCH/DELETE | `/v1/sessions[/{id}]` + `/feedback\|export\|duplicate` | Riwayat sesi: pin/archive, bulk delete, fork, export, feedback turn |
| GET/PATCH/POST | `/v1/providers[/session]` | Daftar provider + pilihan per-sesi (ModelDiscovery) |
| GET | `/v1/channels` | Status channel gateway aktif |
| POST | `/v1/auth/ticket` | Ticket auth UI (`/v1/confirm` dihapus, lihat docs/75) |
| POST | `/v1/listing/draft` | Buat paket draft listing marketplace (docs/73 jalur B; fail-closed 501 bila `agent.listing_draft` off) |
| GET | `/v1/lessons` | Daftar lesson refleksi (docs/77; fail-closed 501 bila provider belum di-wiring) |
| POST | `/v1/lessons/distill` | Distilasi lesson refleksi menjadi draft skill, opsi `min_reinforce` (docs/77; fail-closed 501) |
| GET | `/v1/tls/ca` | Sajikan PEM root CA lokal (docs/82; TANPA auth — pra-trust; fail-closed 501 bila `api.tls` off) |
| POST | `/v1/tls/install-trust` | Pasang root CA ke trust store OS (docs/82; auth + remote loopback saja; fail-closed 403/501) |
| GET | `/v1/tls/status` | Metadata TLS agregat: kedaluwarsa CA/leaf + sisa hari, client_certs on/off (docs/83; auth; 501 bila `api.tls` off) |
| GET/POST | `/v1/tls/clients` | Daftar / penerbitan sertifikat klien + PKCS#12 (docs/83; auth; opt-in `api.client_certs`; 501 bila off) |
| GET | `/v1/tls/mobileconfig` | Profil iOS .mobileconfig membungkus root CA (docs/83; TANPA auth — pra-trust, setara /v1/tls/ca) |
| POST | `/v1/tls/clients/mobileconfig` | Profil iOS gabungan root CA + identitas klien PKCS#12 (docs/84; auth WAJIB — payload berisi key privat; 501 bila `api.client_certs` off) |
| POST | `/v1/device/challenge` | Nonce sekali-pakai untuk device auth PoP (docs/84; TANPA auth by design; 501 bila `api.client_certs` off) |
| POST | `/v1/device/auth` | Verifikasi signature proof-of-possession → token sesi `tiko_devsession_*` 10 menit (docs/84; PoP adalah autentikasinya; 401 bila signature salah) |
| POST | `/v1/assets` | Upload aset publik `{mime, data_base64, filename?}` → URL deterministik `GET /v1/assets/<sha256>` (docs/80; fail-closed 501 bila `agent.assets` off) |
| GET | `/v1/assets/<sha256>` | Serving aset publik TANPA auth (id = sha256 konten, unguessable; read-only, mime allowlist; docs/80 §4.3) |
| POST | `/webhooks/{slack\|teams\|whatsapp\|line\|...}` | Inbound webhook per channel (signature diverifikasi) |

Webhook WhatsApp, Slack, dan LINE dipasang pada server yang sama jika gateway terkait dikonfigurasi.

Token dibuat acak bila `API_TOKEN` tidak diset, minimal 32 karakter jika disediakan manual, disimpan di `data/api.token` dengan POSIX mode `0600`, dan tidak dicetak ke daemon log. Default `API_HOST=127.0.0.1`; port berasal dari `api.port` atau `API_PORT`.

## 5. Scheduler lifecycle

Daemon memperoleh instance lock lebih dahulu, lalu menjalankan MCP, mempersiapkan token, menyiapkan gateway, dan memulai scheduler dengan delivery sink. Shutdown menghentikan scheduler secara bounded dan menutup MCP/gateway sebelum melepas lock. Jangan menjalankan dua daemon untuk profile/data directory yang sama.

## 6. Smoke dan batasan

`bash scripts/smoke_agentd.sh` memeriksa lifecycle/API daemon pada CI. Itu bukan test terhadap kredensial nyata di setiap gateway. Email inbound kini ter-wire di agentd via `ImapPoller` (TLS-only, poll periodik, allowlist pengirim wajib fail-closed, duplikat dedupe). STARTTLS tersedia tetapi callback sertifikat saat ini menerima semua sertifikat invalid, sehingga jangan gunakan direct STARTTLS untuk koneksi yang tidak dipercaya. Gunakan relay lokal dengan validasi TLS upstream sampai source diperbaiki.
