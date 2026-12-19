# 82 — HTTPS Dashboard via CA Lokal Otomatis (tiko.local) — 2026-12

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Status: **Implemented** (opt-in, default off). Referensi: [docs/81](81-LAN-MDNS-ACCESS-2026-12.md) (akses LAN + mDNS), [docs/08](08-PEDOMAN-PENGEMBANGAN.md) §Prinsip utama.

## 1. Masalah

docs/81 memberi akses dashboard via `http://tiko.local:8787` — HTTP murni.
Browser modern kadang memaksa HTTPS-First (koneksi gagal, bukan peringatan),
dan trafik dashboard di LAN berjalan tanpa enkripsi. Opsi HTTPS penuh via CA
publik mustahil untuk nama `.local` (CA publik dilarang menerbitkannya).
Solusi: **CA lokal milik mesin** dengan bootstrap, issuance, serving, dan
renewal **otomatis**; pemasangan trust = satu prompt admin per mesin (by
design OS tidak mengizinkan lebih).

## 2. Kebijakan dependensi (revisi)

Kebijakan lama "tanpa dependensi baru" **dicabut sebagai larangan**.
Dependensi baru **diperbolehkan selama dibutuhkan** dan tidak bertentangan
dengan fitur/algoritma yang sudah ada (prinsip additive-only tetap berlaku).
Syarat:

1. Paket sehat (perawatan aktif, lisensi jelas) dan dipilih minimal.
2. Pin versi via `pubspec.lock`; lintas gerbang supply-chain
   `scripts/verify_deps.py` (OSV, integritas sha256, usia rilis) yang sudah
   jadi job CI.
3. Frasa "tanpa dependensi baru" pada dokumen fitur lama adalah deskripsi
   historis implementasinya, bukan kontrak berkelanjutan.

Fitur ini sendiri tetap tanpa dependensi pub baru: pembuatan sertifikat
memakai binary `openssl` via subprocess (pola `CommandTtsProvider`), karena
dart:io tidak punya API pembuatan X.509.

## 3. Arsitektur

```
api.tls: true
  └─ agentd start
       ├─ LocalCaManager.ensure()          (tiko_runtime/local_ca.dart)
       │    ├─ openssl version             (fail-honest bila tidak ada)
       │    ├─ bootstrap CA (sekali): EC P-256, self-signed 10 tahun,
       │    │   basicConstraints critical CA:TRUE
       │    └─ issue/renew leaf: 90 hari, SAN DNS:tiko.local + localhost
       │        + IP LAN, EKU serverAuth; renewal bila sisa < 14 hari
       ├─ HttpApiServer(securityContext, tlsPort)
       │    └─ start(): HttpServer.bind (HTTP, tetap hidup)
       │          + HttpServer.bindSecure (HTTPS, handler & event stream sama)
       ├─ GET  /v1/tls/ca              — PEM root, TANPA auth (pra-trust)
       └─ POST /v1/tls/install-trust   — pasang CA ke trust store OS;
                                         auth + remote loopback saja
```

- **Satu handler dua listener**: listener HTTPS melayani `_handle` yang sama;
  event WS tetap satu stream (tidak ada duplikasi state gateway).
- **Fail-closed**: openssl tidak ada / command gagal → `ensure()` mengembalikan
  pesan jujur ke stderr, `securityContext` tidak diset, server tetap HTTP.
  Tanpa `api.tls`, perilaku lama persis sama.

## 4. Konfigurasi (section `api`, semuanya default off/aman)

| Knob | Default | Arti |
|---|---|---|
| `api.tls` | `false` | Aktifkan HTTPS + CA lokal otomatis |
| `api.tls_port` | `8443` | Port listener HTTPS (HTTP `api.port` tetap hidup) |
| `api.tls_ca_dir` | `<dataDir>/tls` | Direktori `ca.crt`/`ca.key`/`server.*` |

Contoh:

```yaml
api:
  host: 0.0.0.0
  mdns: true
  tls: true
```

## 5. Otomasi trust store (per platform, 1 prompt admin)

| OS | Perintah (dijalankan endpoint loopback) | Otomasi |
|---|---|---|
| macOS | `security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain ca.crt` dibungkus `osascript ... with administrator privileges` | Dialog password native |
| Windows | `certutil -addstore -f Root ca.crt` via `Start-Process -Verb RunAs` | Prompt UAC |
| Linux | `pkexec sh -c 'cp ca.crt /usr/local/share/ca-certificates/tiko-local-ca.crt && update-ca-certificates'` | Prompt pkexec (Debian-like; distro lain ikuti langkah manual) |

- Endpoint `POST /v1/tls/install-trust` berlapis fail-closed: auth
  (bearer/cookie UI) **dan** remote loopback saja — perangkat LAN lain
  mendapat 403.
- Perangkat lain (HP/laptop keluarga): buka `http://tiko.local:8787/v1/tls/ca`
  (publik, hanya PEM root — private key tidak pernah terekspos) lalu pasang
  manual sesuai OS. **Sekali seumur CA** — sertifikat leaf yang di-renew
  otomatis tetap dipercaya karena chaining ke root yang sama.
- Instalasi senyap tanpa prompt sengaja TIDAK diimplementasikan: memasang
  root CA tanpa konfirmasi adalah perilaku malware; OS memblokirnya dan
  kami tidak mencoba melewati itu.

## 6. Perawatan otomatis

- Cek kedaluwarsa via `openssl x509 -enddate` saat start; sisa < 14 hari →
  reissue (private key leaf baru, root tetap) — tanpa intervensi dan tanpa
  instal ulang di perangkat mana pun.
- Tanpa OCSP/CRL — tidak diperlukan untuk private root.
- Trade-off terdokumentasi (fail-honest): `ca.key` tersimpan di disk mesin
  (chmod 600); siapa pun yang menguasai disk bisa mencetak sertifikat.
  Untuk LAN personal ini acceptable; rotasi CA = hapus `<ca_dir>` lalu
  restart + pasang ulang root di perangkat.

## 7. Verifikasi

- `packages/tiko_runtime/test/local_ca_test.dart` — helper murni (ext leaf,
  parser `notAfter` format openssl GMT, keputusan renewal, argumen command)
  + round-trip bootstrap/issue/no-op-renew/force-renew (dilewati jujur bila
  runner tanpa openssl).
- `packages/tiko_runtime/test/tiko_config_tls_test.dart` — parse knob +
  default fail-closed + port di luar rentang.
- `packages/agent_gateway/test/http_api_tls_test.dart` — `/v1/tls/ca` 200
  PEM/501, `/v1/tls/install-trust` 401/501/200 installer, `boundTlsPort` 0
  tanpa TLS.
- Audit: `audit_docs_index.py`, `audit_empty_catch.py` PASS.

## 8. Batasan yang jujur

- Listener HTTPS tidak di-bind di unit test gateway (butuh sertifikat nyata);
  jalur bindSecure tervalidasi via round-trip openssl + CI smoke daemon.
- Linux non-Debian (Fedora/Arch) perlu langkah manual pertama kali.
- Android/iOS: pasang root CA via profil/sistem (tidak bisa diotomasi dari
  jauh); beberapa app Android non-browser tidak memercayai user CA.
