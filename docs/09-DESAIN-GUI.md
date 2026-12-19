# 09 — Rancangan Desain GUI Tiko Agent (Flat Modern)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.

## Status HEAD — audit 2026-12-19

Selain snapshot desain historis di bawah, working tree kini memiliki mutasi Kanban melalui REST dan kontrol di `tasks_view.dart`, serta pengaturan remote connection pada **Settings → Connection**. HTTP plain non-loopback ditolak. Perubahan Flutter belum diverifikasi dengan Flutter SDK di sandbox; lihat [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19).


> **Status (Desember 2026):** dokumen ini adalah rancangan historis; token dan
> prinsip desainnya masih menjadi acuan, tetapi snapshot layarnya sudah usang.
> Implementasi GUI kini jauh lebih matang daripada snapshot ini (53+ view, 25
> route, shell responsif, i18n id/en). Tambahan Desember 2026: halaman
> **Integrasi** (feed watchlist + webhook kustom + GitHub), kartu digest di
> dashboard, syntax highlighting markdown (`MdSyntax`), dan pencarian dalam
> sesi chat (`ChatSearchBar`). Untuk status GUI/accessibility terkini lihat
> [audit 26 November 2026](17-AUDIT-GUI-CLI-UX-2026-11-26.md); source
> `apps/agent_flutter/lib/ui/theme.dart` tetap menjadi kontrak theme aktif.
> Verifikasi visual perangkat nyata tetap belum dibuktikan.

**Snapshot rancangan lama:** `293c82c` (bukan snapshot status implementasi terkini).

## 1. Referensi desain

Rancangan mengikuti pola konsensus antarmuka AI assistant modern (ChatGPT, Claude, Gemini, Perplexity, Le Chat):

| Pola | Praktik fitur lain | Penerapan di Tiko |
|---|---|---|
| Chat full-width, bukan messenger | Bubble hanya pada pesan pengguna; jawaban asisten memakai permukaan datar dengan align kiri | Pesan asisten = panel `surfaceRaised` tanpa border; pesan user = bubble aksen kanan |
| Lebar baca nyaman | ChatGPT/Claude ±768px | `maxWidth: 760` per pesan, konten halaman dibatasi center |
| Composer pil rounded | Input bulat dengan tombol kirim di dalam, bordernya muncul saat fokus | `TextField` tanpa outline di dalam container radius 24 |
| Permukaan flat berlapis lembut | Bukan shadow keras; hierarki lewat 3 warna permukaan | `bg` < `panel` < `surfaceRaised` |
| Seleksi berbentuk pil | Sidebar ChatGPT/Claude menandai item aktif dengan fill rounded | Indicator NavigationRail/NavigationBar memakai `surfaceSelected` |
| Empty state minimal | Logo + satu kalimat ajakan | Ikon brand + "Mulai percakapan dengan Tiko" |
| Status warna semantik | success/info/warn/danger konsisten lintas halaman | Token `success`, `info`, `warn`, `danger` + varian light |

## 2. Token inti

Semua literal warna/spacing/radius/typography di `apps/agent_flutter` wajib berasal dari `SimpulTheme` (`lib/ui/theme.dart`). Token diakses lewat `BuildContext` Extension (`context.simpulPanel`, dst.) agar light/dark otomatis konsisten.

### 2.1 Warna (dark default)

| Token | Dark | Light | Peran |
|---|---|---|---|
| `bg` | `#0F1115` | `#F5F6F8` | Latar kanvas/scaffold |
| `panel` | `#171A21` | `#FFFFFF` | Panel navigasi, header, composer |
| `surfaceRaised` | `#1C2028` | `#FAFBFC` | Kartu, pesan asisten, dropdown |
| `surfaceHover` / `surfaceSelected` | `#232833` / `#2A3140` | `#EDF0F3` / `#DCE7F0` | Hover row & pil seleksi nav |
| `accent` | `#2A9D8F` | sama | Seed warna: tombol primer, link, indikator fokus |
| `userBubble` / `botBubble` | `#1B3A4B` / `#1E2430` | `#D7ECF5` / `#ECEEF1` | Chat |
| `border` | `#2A2F3A` | `#D8DCE2` | Pembatas 1px antar permukaan flat |
| `muted` | `#9AA0A6` | `#5F6672` | Teks sekunder |
| `warn` / `danger` / `success` / `info` | `#E9C46A` / `#E76F51` / `#57B48A` / `#5B9BD5` | varian gelap | Status semantik |

### 2.2 Spacing, radius, typography

- Spacing skala 4pt: `s=4, m=8, l=12, xl=16, xxl=24, xxxl=32`.
- Radius skala flat: `radiusSmall=8` (chip/kecil), `radius=12` (kartu, input, tombol), `radiusLarge=16` (dialog, kartu besar, pil composer=24 via `radiusPill`).
- Typography: satu keluarga font sistem, hierarki `display 28/w600`, `pageTitle 22/w600`, `sectionTitle 16/w600`, `body 14`, `caption 12`. Warna teks mewarisi ambient `DefaultTextStyle` agar theme light/dark tetap benar.

## 3. Pemetaan token ke komponen

| Komponen | Sumber | Aturan flat |
|---|---|---|
| `ThemeData` | `SimpulTheme.theme(brightness, accent)` | Material 3, `splashFactory` non-riak besar, elevation 0 di semua komponen, pembatas 1px |
| Desktop shell | `lib/shell/desktop_shell.dart` | Rail transparan di atas `bg`, pil seleksi `surfaceSelected`, header brand "Tiko" di atas rail, pembatas 1px |
| Mobile shell | `lib/shell/mobile_shell.dart` | NavigationBar depil `surfaceSelected`, elevation 0 |
| Header halaman | `lib/ui/page_header.dart` | Panel flat + 1px border bawah, dot status runtime, trailing opsional |
| Kartu / dashboard | `_Card` (main.dart) dst. | `surfaceRaised`, radius 16, border 1px, judul `sectionTitle` |
| Form/input | tema global | `filled` dengan `surfaceHover`-lite, radius 12, fokus border aksen 1.5px, tanpa shadow |
| Dialog/snackbar/tooltip | tema global | Radius 12–16, floating snackbar, tanpa elevation |
| Chat | `ChatPage` (`lib/ui/pages/chat_page.dart`) | Asisten full-width max 760 di `surfaceRaised`; user bubble aksen kanan; aksi suara sebagai caption button |
| Composer | `_Composer` (`lib/ui/pages/chat_page.dart`) | Pil radius 24 di `panel`, field borderless, tombol kirim `IconButton.filled` aksen |
| Header chat (GUI-P3) | `ChatPage` (`lib/ui/pages/chat_page.dart`) | Tombol "chat baru" (`add_comment_outlined`) + chip pemilih provider pil `surfaceHover`/border 1px; menu popup popup-menu standar tema |

## 4. Platform paritas

- Satu pohon widget dipakai semua platform; hanya shell yang berganti: NavigationRail (lebar ≥900px) vs NavigationBar (sempit). Karena semua warna berasal dari `Brightness`, Android/Web/Desktop otomatis konsisten.
- Mode Simple/Advanced tetap memfilter route (`GUI-P2-01`); desain tidak menambah/mengurangi destinasi.
- Badge approval pending (`GUI-P0-06`) tetap pada destinasi Approvals di kedua shell.
- Chat baru & pemilih model (`GUI-P3`): tombol di header chat membuat id sesi baru (sesi terealisasi saat pesan pertama dikirim, pola "New chat" umum), dan chip provider di header chat mengubah provider per-sesi via `POST /v1/providers/session` yang sudah ada — meniru pemilih model ChatGPT/Claude.
- Konsolidasi web (Jalur A): `HttpApiServer` melayani hasil `flutter build web` sebagai `webRoot`, sehingga semua permukaan web memakai token yang sama. Dashboard vanilla `apps/agentd/web` (beserta retokenisasi CSS variables-nya) telah dipensiunkan pada fase 3; satu-satunya UI web adalah Flutter Web. Fase 2 menyeragamkan sesi web: index UI yang dilayani agentd menerbitkan cookie sesi same-origin (`tiko_web_session`, HttpOnly + SameSite=Strict) sehingga kolom token di Settings/Bantuan opsional, dan daemon bind loopback otomatis membuka browser ke UI (`TIKO_NO_BROWSER=1` untuk spawn programatik/manual). Rincian penyajian dan keamanan di [10-WEB-UI.md](10-WEB-UI.md).
- Wizard provider (GUI-P0): halaman Providers memuat section "Konfigurasi Provider" — tambah/ubah/hapus entry `providers.chat` di `config/agent.yaml` lewat `GET/POST/DELETE /v1/providers/config` + `POST /v1/providers/test` (probe koneksi) + `GET /v1/providers/presets` (katalog preset). API key plaintext hanya dikirim sekali ke daemon dan disimpan di env file 0600 (`gateway.env`); config hanya memegang SecretRef `env:VAR`. Setiap commit tervalidasi `TikoConfig.load` dan tersimpan sebagai revisi (`data/config_revisions/`) yang bisa di-rollback. Wizard onboarding menambahkan langkah opsional "Hubungkan provider AI" yang memakai dialog yang sama.
- Hot-reload provider (GUI-P3): setelah simpan/hapus provider, GUI otomatis memanggil `POST /v1/providers/config/reload` — daemon me-rebuild provider + decision model + router dari config terbaru sehingga perubahan berlaku LANGSUNG untuk turn baru tanpa restart (snackbar "tersimpan dan langsung aktif"). Tombol sync manual tersedia di header section. Gagal reload (config tidak valid) bersifat fail-closed: state lama dipertahankan, snackbar melaporkan kegagalan. Section lifecycle (MCP server, memory backend, sandbox) tetap butuh restart.
- Pengelola server MCP (GUI-P1): halaman Plugins memuat section "Server MCP — config" — tambah/ubah/hapus/aktifkan entry `mcp.servers` lewat `GET/POST/DELETE /v1/mcp/config` + `PATCH /v1/mcp/config/<id>/enabled`, tanpa mengedit YAML manual. Validasi paritas dengan parser config (id regex, allowlist tool wajib, risk minimal medium, header protokol dilarang, maksimal 8 server). Secret header/env/OAuth plaintext dari wizard dipindah ke env file 0600; config hanya memegang SecretRef `env:VAR`. Commit tervalidasi + versi (rollback), berlaku setelah restart daemon.
- Toggle enable/disable tool (GUI-P1): setiap tool di katalog Plugins memakai saklar aktif/nonaktif via `POST /v1/tools/enabled` — berlaku LANGSUNG (hot) di registry (tool disembunyikan dari model + eksekusi ditolak) dan dipersist ke `tools.disabled` di config (tervalidasi + versi). Toggle yang menunjuk tool yang belum terdaftar (MCP/script dimuat belakangan) tetap disimpan sehingga persisten lintas restart.
- Pengaturan algoritma agent (fase 56): halaman "Algoritma agent" (pintasan dari Settings) merender snapshot whitelist `GET /v1/config/agent` per section (bool → switch, angka → field, enum → dropdown, list → field CSV) dan menyimpan perubahan via `PATCH /v1/config/agent` all-or-nothing (validasi tipe + rentang paritas parser, satu revisi terevisi). Hanya path whitelist yang tampil; secret (`providers`, `gateway`) tidak pernah diekspos dan `*_api_key` wajib referensi `env:VAR`. Snackbar sukses melaporkan revisi dan status penerapan: subset flag aman (deliberasi, twin, task classifier — fase 56 fase D) langsung aktif (`applied: live`), sisanya berlaku setelah restart daemon (`applied: pending_restart`).
- Monitor runtime (fase 56 fase E): payload `GET /v1/status` memuat `agent_monitor` — status twin adversarial (`enabled`, pemakaian harian `calls_today/max_calls_per_day`) dan sinyal deliberasi; panel Settings merendernya sebagai baris read-only tambahan pada "Daemon — status runtime" (tidak tampil bila daemon lama belum mengirim key tersebut).
- Form kredensial channel (GUI-P2): setiap kartu di halaman Channels memakai tombol konfigurasi yang membuka dialog form env var channel via `POST /v1/channels/<channel>/env` — nilai disimpan daemon ke env file 0600 (`gateway.env`) dan aktif setelah restart (UI melaporkan `restart_required`). Snapshot `GET /v1/channels` kini menyertakan flag `env_set` per nama env (indikator "terisi/belum"), dan nilai secret tidak pernah di-echo ke GUI.
- Backup/export settings (GUI-P2): halaman Settings memuat section "Backup & export" via `POST /v1/backup/export` — snapshot config (YAML + meta riwayat revisi + daftar nama env channel) ditulis ke `data/backups/config-<timestamp>.json`. Nilai secret (`gateway.env`) tidak pernah disertakan di file backup.
- Backup restore/import (GUI-P4 lanjutan): kartu yang sama memuat tombol "Restore" yang membuka dialog pilih snapshot dari `GET /v1/backup/list`, lalu `POST /v1/backup/restore` dengan `{name, sections?}`. Daemon memvalidasi YAML snapshot fail-closed (TikoConfig.load sebelum commit) dan menulis config baru atomik via ConfigStore sebagai revisi baru (`actor: gui-restore`); secret env tidak tersentuh. Path traversal diblokir — nama backup divalidasi karakter aman; config tidak valid ditolak 400 tanpa menyentuh file config.
- Restore selektif (GUI-P4 lanjutan): `sections` berisi daftar key top-level (mis. `["providers", "hooks"]`) — hanya section itu yang ditimpa dari backup via `ConfigStore.replaceKeys`; section lain tetap dari config aktif. Daftar section tersedia per backup di respons `GET /v1/backup/list` (`details[].sections`) dan ditampilkan sebagai chips di dialog restore (kosong = restore penuh).
- Backup data pengguna (GUI-P4 lanjutan): tombol "Backup data" via `POST /v1/backup/export-data` — snapshot file data (sesi `sessions.json`, memori `layered_memory.json`, fakta, memori kurasi `memories/*.md`, jobs) ke `data/backups/data-<timestamp>.json`. File vektor sqlite tidak disertakan (index dapat dibangun ulang). Restore via `POST /v1/backup/restore-data` `{name}` — key file divalidasi whitelist, tulis atomik (temp + rename).
- Auto-backup harian (GUI-P4 lanjutan): daemon membuat snapshot config + data otomatis tiap 24 jam (pemeriksaan tiap jam, marker `data/backups/.last_auto_backup`) dengan retensi 7 snapshot terbaru per jenis (`pruneBackups`). Opt-out via env `TIKO_BACKUP_AUTO=false`; interval via `TIKO_BACKUP_INTERVAL_HOURS`; retensi via `TIKO_BACKUP_KEEP`.
- Unduh snapshot ke perangkat (GUI-P4 lanjutan): dialog restore memuat ikon unduh per snapshot via `GET /v1/backup/download/<name>` — daemon mengembalikan isi file `{name, content_base64, size_bytes}` (nama divalidasi karakter aman, path traversal diblokir 400); GUI men-decode base64 dan menyimpan via `artifact_saver` (Web: anchor download `package:web`; desktop/mobile: folder Downloads, fallback temp).
- Push backup ke remote (GUI-P4 lanjutan): setelah auto-backup, daemon mengirim snapshot config + data terbaru ke penyimpanan remote WebDAV/S3-compatible (PUT per file). Konfigurasi via env `TIKO_BACKUP_REMOTE_URL` (base URL direktori, wajib untuk mengaktifkan) + opsional `TIKO_BACKUP_REMOTE_USER`/`TIKO_BACKUP_REMOTE_PASSWORD` (Basic auth). Best-effort — kegagalan jaringan tidak pernah mengganggu siklus backup lokal (aturan 3-2-1).
- Halaman Riset (GUI-P4, paritas `/research` TUI): destinasi baru "Research" menampilkan daftar run riset otomatis (Fase D) via `GET /v1/research/runs`, detail + laporan per run via `GET /v1/research/runs/<id>`, dan dialog "Mulai riset" (pertanyaan + paralelisme 1–4) via `POST /v1/research/run`.
- Halaman Tim bot (GUI-P4, paritas `bot team` TUI): destinasi baru "Bot teams" mengelola tim (buat/edit/hapus via `GET/POST/PUT/DELETE /v1/teams*`, anggota 1–12 per tim) dan menjalankan tim via dialog goal + verify command + paralelisme (`POST /v1/teams/run`). Pemantauan live run tetap di Mission Control.
- Kartu ESTOP (GUI-P4, paritas `/pause`/`/resume` TUI): Dashboard menampilkan status safety switch via `GET /v1/estop` — engage (dengan alasan) / release via `POST /v1/estop`. In-flight turn tidak pernah dibunuh; hanya turn baru yang dijeda.
- Kartu Insight pemakaian (GUI-P4, paritas `/insights [days]` TUI): Dashboard menampilkan ringkasan ledger biaya (turn, token, tool call, biaya, tingkat sukses, model teratas) dengan pilihan jendela 7/30/90 hari via `GET /v1/insights?days=N` (clamp 1–365 di gateway).
- Kompaksi manual sesi (GUI-P4, paritas `/compact` TUI): menu opsi percakapan di halaman Chat history memuat aksi "Compact" via `POST /v1/sessions/<id>/compact` — pipeline sama dengan command TUI; sesi tidak ditemukan → 404.
- Bantuan slash command (GUI-P4, paritas `/help` TUI): tombol terminal di bar input chat membuka dialog daftar perintah runtime (`/btw`, `/compact`, `/plan`, `/insights`, `/pause`, `/resume`, `/fast`, `/reasoning`, `/feedback`) — semua diketik langsung di kolom chat.
- Katalog A2UI (GUI-P4): halaman Interactive UI menampilkan seksi katalog komponen yang diizinkan runtime (`GET /v1/surfaces/catalogs`) — id katalog + jumlah komponen, sehingga batasan UI dinamis terlihat oleh user.

## 5. Aturan perubahan

1. Dilarang menaruh literal `Color(0x...)` baru di luar `SimpulTheme`; pakai token atau `Theme.of(context).colorScheme`.
2. Elevation/shadow dilarang kecuali scrim modal; hierarki memakai lapisan warna permukaan.
3. Perubahan token harus dicek lintas light/dark dan lebar sempit/lebar (`flutter test test/widget_test.dart test/app_shell_test.dart`).
4. Status penerapan GUI dilaporkan dengan label `Implemented`/`Partial` mengikuti kontrak dokumentasi `00-INDEX.md`.
