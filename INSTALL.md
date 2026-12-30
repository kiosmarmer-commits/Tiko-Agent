# Instalasi Tiko Agent

Dokumen ini adalah panduan instalasi **source repository** Tiko-Agent. Ini menggantikan petunjuk lama yang hanya menjelaskan ekstraksi UI-repair overlay.

## 0. Instalasi sekali-perintah (Linux/macOS)

Cara tercepat — satu perintah mengurus semuanya (Dart SDK bila perlu,
dependensi, compile, dan pemasangan biner ke `~/.local/bin`):

```bash
git clone https://github.com/kiosmarmer-commits/Tiko-Agent.git
cd Tiko-Agent
bash install.sh
```

Opsi:

```bash
bash install.sh --prefix /opt/tiko/bin   # lokasi biner kustom
bash install.sh --skip-dart-install      # pakai dart yang sudah ada
bash install.sh --help                   # daftar lengkap
```

Yang dilakukan installer: pasang Dart SDK stabil (pin 3.13.4, sama dengan CI)
ke `~/.tiko/dart-sdk` bila `dart` tidak ada/terlalu tua, `dart pub get`,
compile `tiko`/`agentd` ke `build/`, smoke test staging dan daemon
loopback, pasang atomik ke prefix, lalu pastikan prefix biner ada di PATH (set shell rc;
lewati dengan `--no-path`). Bila `tiko: command not found` muncul setelah
install, jalankan `source ~/.bashrc` (atau buka terminal baru) — installer
telah menambahkan `export PATH="$HOME/.local/bin:$PATH"` ke shell rc.

Yang **tidak** dilakukan (jujur): memasang Flutter SDK/membangun client
Flutter, dan mengonfigurasi provider LLM — jalankan `tiko setup --provider
mock` setelah install (lihat bagian 2), atau wizard interaktif `tiko setup
--interactive` yang menampilkan menu bernomor/panah (↑/bawah + Enter) untuk
memilih tipe provider, lalu menyimpan config + `gateway.env` (permission 600)
dengan konfirmasi timpa bila config sudah ada. `gateway.env` dimuat otomatis
oleh runtime/daemon saat start (variabel yang sudah ada di shell tetap menang).

## 0a. Binary release dan provenance

Installer release selalu mewajibkan checksum yang exact untuk `tiko` dan
`agentd`. Untuk memverifikasi provenance SLSA juga, gunakan GitHub CLI dan
flag eksplisit:

```bash
bash scripts/install.sh --verify-provenance
```

Release Android membutuhkan secret CI `ANDROID_KEYSTORE_BASE64`,
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, dan `ANDROID_KEY_PASSWORD`.
Secret tidak boleh ditulis ke repository atau dicetak di log. Workflow release
akan gagal jika signing tidak tersedia, bukan mempublikasikan APK tanpa
signature.

## 1. Persyaratan

- Git.
- Python 3 untuk audit supply-chain pada installer.
- Dart SDK minimal sesuai constraint root `pubspec.yaml`: `^3.8.0`. CI snapshot memakai Dart 3.13.4.
- Client Flutter (`apps/agent_flutter`) butuh Dart `^3.11.0` (karena `shared_preferences
  2.5.6`) — praktisnya Flutter 3.47.5 atau lebih baru, sama dengan snapshot CI.
- Flutter SDK hanya untuk menjalankan client Flutter; CI snapshot memakai Flutter 3.47.5.
- Ollama atau API provider hanya bila ingin menggunakan model nyata. Provider `mock` cukup untuk smoke awal.
- Untuk isolasi proses tool/MCP, host perlu sandbox OS yang didukung; tanpa itu fitur yang mensyaratkan sandbox harus fail-closed/tidak tersedia.

## 2. Linux / VPS / komputer

```bash
git clone https://github.com/kiosmarmer-commits/Tiko-Agent.git
cd Tiko-Agent
dart --version
dart pub get

dart run apps/tiko/bin/tiko.dart setup --provider mock
dart run apps/tiko/bin/tiko.dart config validate
dart run apps/tiko/bin/tiko.dart doctor
```

Mulai chat:

```bash
dart run apps/tiko/bin/tiko.dart chat
```

Pilih provider Ollama:

```bash
ollama pull qwen2.5:3b
dart run apps/tiko/bin/tiko.dart setup --provider ollama
```

Periksa `config/agent.yaml`, terutama `providers.chat`, `providers.default_chat`, `providers.tiers`, `decision`, `search`, `security`, `storage`, `api`, dan `mcp`. Setup awal dengan `--provider ollama` mengasumsikan Ollama tersedia pada alamat default `http://127.0.0.1:11434`.

Pengaturan interaktif di terminal (tanpa mengedit YAML manual):

```bash
tiko settings               # menu panel: provider, model, base_url, API key
                            # (SecretRef), mode keamanan, port, fitur vision
```

Di REPL chat, `/settings` membuka panel yang sama. Semua perubahan melalui
`ConfigStore.setPath` — tervalidasi dan ber-revisi (`tiko config rollback
<rev>` untuk mengembalikan).

## 3. Android / Termux

Di Termux, clone repository lalu jalankan helper:

```bash
pkg update -y
pkg install -y git dart curl
git clone https://github.com/kiosmarmer-commits/Tiko-Agent.git
cd Tiko-Agent
bash scripts/termux_setup.sh
```

Helper `termux_setup.sh` memperbarui paket, memastikan paket `dart`, `git`, `curl`, dan menjalankan `dart pub get`. Secara default helper menyiapkan CLI/daemon saja. Untuk membangun Web UI juga, gunakan `bash scripts/termux_setup.sh --with-web` pada environment yang sudah memiliki Flutter SDK. Setelahnya buat konfigurasi:

```bash
dart run apps/tiko/bin/tiko.dart setup --provider mock
# atau, setelah Ollama/provider tersedia:
# dart run apps/tiko/bin/tiko.dart setup --provider ollama

dart run apps/tiko/bin/tiko.dart config validate
dart run apps/tiko/bin/tiko.dart doctor
```

Jalankan daemon:

```bash
bash scripts/run_agentd.sh
```

API tetap dapat digunakan tanpa Web build. Jika Web UI belum di-build, script mencetak peringatan dan `/` akan mengembalikan 404 sampai `flutter build web --release` selesai atau `WEB_ROOT` disetel. Setelah Web UI tersedia, buka `http://127.0.0.1:8787/` dari browser pada perangkat yang sama. API token berada di `data/api.token`; file tersebut harus tetap privat. `termux-wake-lock` dapat membantu menjaga proses, tetapi tidak menjamin Android tidak menghentikan daemon.

## 4. Web UI

Alternatif menjalankan langsung:

```bash
dart run apps/agentd/bin/agentd.dart --api
```

Default host API adalah `127.0.0.1`, default port `8787` (dapat diubah melalui `API_PORT` atau konfigurasi). Token dibuat secara acak jika `API_TOKEN` tidak diberikan, harus minimal 32 karakter bila ditentukan manual, dan ditulis ke `data/api.token` dengan permission POSIX `0600`. Endpoint `/health` terbuka; endpoint `/v1/*` terautentikasi.

Jangan ubah `API_HOST` menjadi `0.0.0.0` kecuali memahami risiko, mengamankan jaringan, dan menambahkan TLS/reverse proxy yang sesuai.

**Bundle Web UI pada release**: release GitHub menerbitkan asset `tiko-web-ui.zip` (hasil `flutter build web --release` dari CI, beserta attestation SLSA) sehingga tidak perlu memasang Flutter SDK lokal. Installer release (`scripts/install.sh`) otomatis mengunduh, memverifikasi SHA256, dan mengekstrak bundle ke `<prefix>/share/tiko-web` bila tersedia — kegagalan tidak membatalkan instalasi biner. `tiko update` juga membangun Web UI bila Flutter SDK terpasang (fail-soft). Secara manual: Unduh dan ekstrak, lalu arahkan daemon ke bundle tersebut:

```bash
# unduh asset tiko-web-ui.zip dari release terbaru, lalu:
unzip tiko-web-ui.zip -d "$HOME/.tiko/web"
export WEB_ROOT="$HOME/.tiko/web/apps/agent_flutter/build/web"
tiko daemon restart
```

Verifikasi availability UI tanpa menebak dari 404: `curl -s http://127.0.0.1:8787/v1/status -H "Authorization: Bearer $(cat data/api.token)"` menampilkan field `web_ui {available, url}`. Untuk auto-membuka browser saat start: `tiko daemon start --open-browser`.

## 5. Flutter Android / Web

Jalankan daemon dahulu, lalu terminal kedua:

```bash
cd apps/agent_flutter
flutter pub get
TOKEN="$(tr -d '\r\n' < ../../data/api.token)"
flutter run --dart-define=API_TOKEN="$TOKEN" --dart-define=API_BASE=http://127.0.0.1:8787
```

Untuk Android Emulator yang mengakses daemon di komputer host, ganti base URL ke `http://10.0.2.2:8787`; URL alias emulator ini juga diterima di Settings pada Android. Untuk perangkat fisik atau daemon remote lainnya, gunakan HTTPS dan alamat host yang dapat dijangkau perangkat tanpa membuka port tanpa perlindungan.

Build Flutter Web:

```bash
cd apps/agent_flutter
flutter pub get
flutter analyze
flutter test
flutter build web --release
```

Hasil build ini menjadi satu-satunya web dashboard agentd: setelah daemon dijalankan, UI tersedia di `http://127.0.0.1:8787/` (browser terbuka otomatis) tanpa perlu memasukkan token; bila build belum ada, daemon mencetak instruksi build. Cookie LAN non-loopback hanya diterbitkan melalui HTTPS dengan `api.ui_cookie_lan: true`; HTTP LAN tetap memerlukan bearer token. Rincian di `docs/10-WEB-UI.md`.

## 6. Smart home dan gateway tambahan

Provider smart-home berada di `packages/agent_gateway` dan menggunakan kontrak
seragam `SmartHomeProvider`. Saat ini tersedia:

- Home Assistant REST + WebSocket (`TIKO_HOME_ASSISTANT_URL`, `TIKO_HOME_ASSISTANT_TOKEN`);
- Tuya Cloud OpenAPI dengan HMAC-SHA256 (`TIKO_TUYA_CLIENT_ID`, `TIKO_TUYA_CLIENT_SECRET`, `TIKO_TUYA_ACCESS_TOKEN`, opsional `TIKO_TUYA_BASE_URL`);
- SONOFF/eWeLink CUBE/iHost REST + SSE (`TIKO_EWELINK_URL`, `TIKO_EWELINK_TOKEN`);
- Google Home SDM langsung (`TIKO_GOOGLE_SDM_PROJECT_ID`, `TIKO_GOOGLE_SDM_TOKEN`). Google Home juga dapat dihubungkan melalui Home Assistant.

Provider sudah ter-wire ke tool `smart_home` dan REST `agentd`; eksekusi perangkat
memerlukan approval melalui Approval Center. Home Assistant/eWeLink memiliki
push event dengan reconnect, sedangkan Tuya/Google SDM memakai polling 15 detik
sebagai fallback. Flutter menampilkan detail perangkat dan automasi durable untuk
perubahan status/cron. Konfigurasi, schema rule, endpoint, dan batas QA baca
`docs/131-SMART-HOME-REALTIME-AUTOMATION-2026-12.md`. Jangan menyimpan token di
YAML, source, atau rule automasi.

## 7. Validasi lengkap

Dari root repository:

```bash
bash scripts/validate.sh
```

Workflow CI melakukan strict Dart analysis, test seluruh workspace member yang memiliki test, smoke CLI/config/daemon, compile entrypoint, dan Flutter analyze/test/web build. `scripts/validate.sh` menjalankan Flutter validation juga; jalankan `scripts/flutter_validate.sh` tersendiri bila hanya ingin menguji client.

## 7a. Self-update (`tiko update`) dan service systemd

`tiko update` memiliki dua mode, dipilih otomatis:

- **Mode source** — dijalankan di dalam repo Tiko (working tree bersih):
  fetch + merge `--ff-only` + pub get + compile + install atomik.
- **Mode release** — di luar repo, atau pakai flag `--release`: mengunduh
  biner langsung dari GitHub release terbaru (tanpa git clone), memverifikasi
  SHA256 exact (+ provenance SLSA dengan `--verify-provenance`), smoke test
  staged, install atomik dengan rollback, dan opsional ekstraksi
  `tiko-web-ui.zip` ke `<prefix>/share/tiko-web`.

```bash
tiko update                # auto-detect mode; release mode tanpa git clone
tiko update --release      # paksa mode release walau di dalam repo
tiko update --dry-run      # tampilkan rencana tanpa efek samping
tiko update --no-restart   # jangan restart daemon otomatis
tiko update --prefix /opt/tiko/bin
```

Mode source (repo yang sudah di-clone):

```bash
tiko update                # fetch + merge --ff-only + pub get + compile
                           # + install atomik ke prefix + smoke test
tiko update --dry-run      # tampilkan rencana tanpa efek samping
tiko update --no-restart   # jangan restart daemon otomatis
tiko update --prefix /opt/tiko/bin
```

Yang ditegakkan `tiko update`:

- **Precheck fail-closed** — bukan repo git atau working tree kotor → ditolak
  (commit/stash dulu); branch lokal divergen dari origin → ditolak, tarik manual.
- **Sudah terbaru → no-op** — HEAD == origin/<branch> berarti tidak ada ESTOP,
  tidak ada compile (idempoten, aman dipanggil dari cron).
- **ESTOP otomatis** — selama update, pekerjaan baru (scheduler/gateway) ditahan
  sentinel `<dataDir>/ESTOP`; in-flight tidak dibunuh; ESTOP di-release di akhir
  (kecuali sudah engaged sebelumnya — milik user, tidak disentuh).
- **Build semua dulu, install belakangan** — satu compile gagal → abort, biner
  terpasang tidak pernah setengah terganti. Install atomik via rename, plus
  smoke test `--help` per biner.
- **Restart daemon** — hanya bila daemon tereksekusi jalan; gagal restart
  dilaporkan, update tetap sukses (`tiko daemon restart` manual).

Agar daemon hidup terus tanpa sesi login (VPS/headless), pasang unit systemd
user yang tersedia di repo:

```bash
mkdir -p ~/.config/systemd/user
cp deploy/tiko-agentd.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now tiko-agentd
sudo loginctl enable-linger "$USER"   # supaya jalan tanpa login
```

Unit memakai `Restart=on-failure` (maks 5 restart/300 detik — fail-closed,
tidak crash-loop diam-diam), `WorkingDirectory` mengarah ke clone repo
(sesuaikan bila beda), dan menyetel `LD_LIBRARY_PATH=~/.local/lib` untuk
libsqlite3 lokal. Log: `journalctl --user -u tiko-agentd -f`.

## 7b. Multi-profil (opsional)

Multi-profil memberikan home terpisah per konteks (mis. kerja vs pribadi):
config, workspace, data, dan secret tidak bercampur. Registry-nya ada di
`<TIKO_HOME|~/.tiko-agent>/profiles.json`.

```bash
tiko profile create kerja      # buat profil baru
tiko profile use kerja         # jadikan profil aktif (registry)
tiko profile list --json       # daftar profil (kontrak JSON CLI)
tiko profile delete kerja      # hapus dari registry
```

- Semua command menerima `--profile NAME`. Prioritas resolusi:
  `--profile` > env `TIKO_PROFILE` > profil aktif registry > home default.
- Nama profil valid: `^[a-z0-9][a-z0-9_-]{0,31}$`.
- Home profil: `<TIKO_HOME|~/.tiko-agent>/profiles/<nama>`. Config relatif
  (`config/agent.yaml`), workspace, dan data otomatis terisolasi di dalamnya.
- GUI desktop: pilih profil di Settings -> Koneksi (berlaku setelah aplikasi
  dimulai ulang); daemon di-bootstrap pada home profil yang dipilih.
- Ingat token (opt-in, default off): toggle di Settings menyimpan token daemon
  terenkripsi (SecretStore) di `<home-profil>/data/api.secrets`. Butuh env
  `TIKO_SECRET_PASSPHRASE` - tanpa env itu token tidak pernah disimpan
  (fail-closed). Mematikan toggle menghapus secret tersimpan.

## 8. Troubleshooting

| Gejala | Pemeriksaan |
|---|---|
| `tiko: command not found` | prefix biner belum di PATH: `source ~/.bashrc` atau buka terminal baru; installer menambahkan `export PATH="$HOME/.local/bin:$PATH"` ke shell rc (jalankan ulang `bash install.sh` bila belum) |
| `tiko update` menolak (tree kotor/divergen) | sengaja fail-closed: `git status` + `git stash` atau commit dulu, lalu ulangi |
| Konfigurasi ditolak | `tiko config validate`; secret harus berupa `env:NAMA_VAR`, bukan nilai mentah |
| Provider tidak tersedia | Periksa `providers.default_chat`, `providers.chat`, endpoint, model, dan variabel secret. `gateway.env` (hasil wizard) dimuat otomatis saat runtime start — variabel yang di-export di shell tetap menang. Setelah mengubah config, jalankan `tiko daemon restart` agar tersens |
| Daftar model kosong di pemilih model | Discovery hanya jalan untuk provider yang terkonfigurasi (API key valid dari `gateway.env`): openai_compat/openai/gemini/deepseek via `GET {base}/models`, `ollama_native` via `GET {base}/api/tags` (daemon Ollama harus jalan); provider lain memakai model dari config. Daftar ter-cache 15 menit |
| API port dipakai proses lain | `tiko doctor`; cek `api.port` atau `API_PORT`; jangan membunuh PID yang tidak dikenal |
| UI offline | Periksa daemon, URL, token di Settings, dan `/health` |
| SQLite gagal dibuka | `tiko doctor`; runtime dapat beralih ke JSON fallback dengan status degraded |
| MCP tidak aktif | Periksa `mcp.servers`, allowlist, SecretRef, dan ketersediaan sandbox OS; proses dimulai oleh daemon setelah instance lock |
| Shell/MCP/script tidak aktif | Periksa hasil deteksi sandbox host; jangan menganggap `proot` setara isolasi OS |
| Job tidak terkirim ke channel | Pastikan gateway channel tersebut diaktifkan; scheduler tidak mengirim silang ke gateway lain |
| Aturan `hooks:` tidak terpicu | Periksa `data/daemon.log` untuk issue `hooks[N]` (aturan invalid dilompati, tidak mematikan daemon); event `hook.executed` di EventBus mencatat outcome tiap fire; snapshot aturan+statistik juga ada di `/v1/plugins` (`hooks`). Script harus relatif di dalam workspace — aturan invalid tidak dijalankan (fail-closed) |

Jangan commit `data/api.token`, `.env`, token bot, API key, atau file data runtime.
