# Runbook Troubleshooting Tiko Agent

> Status: panduan operasional berbasis kejadian nyata. Gejala di bawah
> disusun dari insiden aktual (web UI 404, port 8787 dipakai daemon orphan,
> error simpan provider di GUI). Perintah diasumsikan dijalankan di host
> tempat daemon berjalan; ganti path sesuai instalasi Anda.

## Gejala → penyebab → solusi

### 1. Web UI mengembalikan 404 padahal `tiko daemon status` = running

- **Penyebab**: daemon tidak menemukan web root (`webRoot = null`). Penyebab
  umum: Web UI belum di-build, daemon di-start dari working directory yang
  bukan repo root, atau instance daemon lama yang di-start sebelum build.
- **Cek cepat**:
  ```bash
  curl -i http://127.0.0.1:8787/ | head -3          # 404 = web root null
  curl -s http://127.0.0.1:8787/v1/status -H "Authorization: Bearer $(cat data/api.token)"
  # field web_ui.available = false mengonfirmasi UI tidak tersedia
  tail -20 data/daemon.log                          # cari "Web UI tidak tersedia"
  ```
- **Solusi**:
  ```bash
  cd apps/agent_flutter && flutter build web --release   # butuh Flutter SDK
  # atau gunakan bundle release: unduh asset tiko-web-ui.zip dari GitHub release
  export WEB_ROOT=/abs/path/ke/build/web
  tiko daemon restart
  ```
- Daemon sekarang juga mencari kandidat `build/web` relatif terhadap cwd dan
  `apps/agent_flutter/build/web` relatif terhadap repo root.

### 2. Browser menampilkan ERR_CONNECTION_CLOSED padahal curl berhasil

- **Penyebab**: browser memakai `localhost` (resolusi IPv6 `::1`) sementara
  daemon hanya listen IPv4 `127.0.0.1`, proxy browser mengalihkan request,
  atau daemon sebenarnya sudah mati.
- **Cek cepat**:
  ```bash
  curl -s -o /dev/null -w '127.0.0.1 -> %{http_code}\n' http://127.0.0.1:8787/
  curl -s -o /dev/null -w 'localhost -> %{http_code}\n' http://localhost:8787/
  env | grep -i proxy
  ```
- **Solusi**: buka `http://127.0.0.1:8787/` langsung di browser; bila ada
  proxy, set `no_proxy=localhost,127.0.0.1`.

### 3. Port 8787 dipakai daemon orphan (di-start dari direktori lain)

- **Penyebab**: lock & token daemon tersimpan di `data/` relatif terhadap
  working directory saat start. `tiko daemon stop` dari cwd lain tidak
  menemukan lock daemon tersebut.
- **Cek cepat**:
  ```bash
  ps aux | grep -i [a]gentd
  tiko doctor    # check "port 8787" melaporkan dipakai proses lain
  ```
- **Solusi**: hentikan proses lama, bersihkan lock stale, start ulang dari
  repo root:
  ```bash
  pkill -f '/root/.local/bin/agentd'   # sesuaikan path binary Anda
  rm -f /root/Tiko-Agent/apps/agent_flutter/data/tiko.lock
  cd /root/Tiko-Agent && tiko daemon start
  ```
- Sejak perbaikan, `tiko daemon start` menolak lebih awal dengan aksi
  `port_in_use` daripada melaporkan success palsu.

### 4. `tiko daemon start` melaporkan running:true tetapi request gagal

- **Penyebab (lama)**: health check dijawab daemon lama sementara proses
  baru mati karena bind gagal (false positive).
- **Solusi (sudah diperbaiki)**: start kini memverifikasi proses spawn masih
  hidup dan menolak lebih awal bila port sudah sehat tanpa lock milik kita.
  Jika tetap terjadi, baca `data/daemon.log` — baris `Gagal bind port`
  menandakan konflik port.

### 5. Config tidak ditemukan saat daemon start

- **Penyebab**: `TIKO_CONFIG` diresolve relatif terhadap cwd.
- **Solusi**: jalankan `tiko daemon start` dari repo root, atau set
  `TIKO_CONFIG` absolut. Sejak perbaikan, path relatif otomatis fallback ke
  repo root bila tidak ditemukan di cwd.

### 6. Simpan provider di GUI error "butuh API key" untuk Ollama lokal

- **Penyebab (lama)**: semua `openai_compat` diwajibkan API key meski
  `base_url` mengarah ke server lokal tanpa autentikasi.
- **Solusi (sudah diperbaiki)**: provider dengan `base_url` loopback/private
  tidak lagi diwajibkan API key. Bila masih memakai build lama, edit config
  manual di `config/agent.yaml`.

### 7. Error "Null check operator used on a null value" saat simpan di web UI

- **Penyebab**: build Flutter web lebih lama dari source — error response
  daemon ditelan lalu null-assertion melempar pesan generik.
- **Solusi**: rebuild Web UI dari source terbaru
  (`cd apps/agent_flutter && flutter build web --release`). Sejak perbaikan,
  error daemon ditampilkan apa adanya.

### 8. Ingin mengganti provider default (mis. mock → ollama)

- **Dari UI (sejak perbaikan)**: Provider Manager → icon bintang pada baris
  provider non-default ("Jadikan provider default"). UI mencoba hot-reload;
  bila gagal, restart daemon.
- **Dari config**: ubah `providers.default_chat: ollama_local` di
  `config/agent.yaml`, lalu `tiko daemon restart`.
- **Dari CLI**: `tiko settings` → "Provider utama".

## Lokasi penting untuk debugging

| Artefak | Lokasi default |
|---|---|
| Log daemon | `<cwd-saat-start>/data/daemon.log` |
| Token API | `<data>/api.token` (permission 0600) |
| Lock daemon | `<data>/tiko.lock` |
| Revisi config | `<data>/config_revisions/` (`r<N>.yaml` + `r<N>.meta.json`) |
| Config aktif | `config/agent.yaml` di repo root |
| Env secret provider | `<data>/gateway.env` (0600) |

### 9. `tiko update` gagal: working tree kotor / merge gagal

- **Penyebab lama**: `tiko update` (mode source) menolak bekerja saat
  working tree kotor karena `git pull --ff-only` tidak aman dengan
  perubahan lokal. Solusi lama merepotkan: commit/stash manual dulu.
- **Sekarang (otomatis)**: update memakai `git merge --ff-only
  --autostash` — perubahan tracked sementara di-stash otomatis dan
  dikembalikan sesudah merge. File untracked (`config/`, `data/`) tidak
  disentuh. Tidak perlu bersih-bersih manual lagi.
- **Bila merge tetap gagal**: penyebab umum adalah file untracked yang
  tertimpa update, atau branch lokal divergen. Pulihkan stash bila
  tertinggal dengan `git stash list` lalu `git stash pop`, selesaikan
  konflik manual, lalu ulangi `tiko update`.

#### Pengaman instalasi `tiko update` (sejak autostash + rollback)

- Update sekarang memakai **lock cross-process** (`<dataDir>/tiko-update.lock`);
  bila update lain sedang berjalan, perintah ditolak sampai lock bebas.
- Setiap biner di-**stage** ke `<prefix>/.<name>.tiko-update`, di-`chmod +x`,
  dan di-**smoke test sebelum** binary lama diganti. Backup binary lama
  disimpan di `<prefix>/.tiko-update-backup/`; bila install atau smoke
  terpasang gagal, **rollback** mengembalikan binary lama secara otomatis.
- Setelah install, update menjalankan **smoke daemon loopback** best-effort
  (config temporer + port bebas); kegagalan smoke ini tidak membatalkan
  update — periksa dengan `tiko doctor`.
- Bila `<prefix>` belum di PATH, update menampilkan hint `export PATH=...`.
