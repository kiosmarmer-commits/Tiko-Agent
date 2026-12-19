# 83 — Sertifikat Klien (mTLS issuance), Profil iOS/PKCS#12, GUI Status TLS — 2026-12

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.

## Status HEAD — audit 2026-12-19

Penerbitan sertifikat klien, PKCS#12, profil root-CA, dan profil iOS gabungan tersedia. GUI Flutter kini memiliki wiring source untuk `POST /v1/tls/clients/mobileconfig`: konfirmasi pengguna, response plist mentah, dan unduhan aman; isi profil tidak disimpan di state atau ditampilkan. **Enforcement mTLS pada gateway belum diimplementasikan**; issuance tidak boleh dibaca sebagai bukti bahwa semua koneksi mewajibkan sertifikat klien. Analyze/test Flutter dan QA perangkat nyata tetap menunggu host. Lihat [status gap](63-STATUS-GAP.md#2-batasan-yang-masih-terbuka).


Status: **Implemented** (opt-in, lanjutan docs/82). Referensi: [docs/82](82-TLS-LOCAL-CA-2026-12.md), [docs/81](81-LAN-MDNS-ACCESS-2026-12.md).

## 1. Ringkasan

Tiga pelengkap fitur TLS docs/82, semua additive dan fail-closed:

1. **Issuance sertifikat klien** — identitas per perangkat (EKU `clientAuth`)
   + bundel PKCS#12 (.p12/PFX) untuk import di Windows/macOS/iOS.
2. **Profil iOS `.mobileconfig`** — profil publik membungkus root CA
   (`com.apple.security.root`) untuk instalasi trust satu-tap; profil gabungan
   melalui endpoint ter-autentikasi juga dapat membungkus identitas klien
   PKCS#12. Instalasi tetap butuh konfirmasi user di iPhone/iPad.
3. **GUI status TLS** — kartu di Security: kedaluwarsa CA/leaf, unduh CA,
   profil iOS, pasang CA di mesin ini, terbitkan sertifikat klien.

## 2. Sertifikat klien (issuance)

- `LocalCaManager.issueClientCert({device_id, days, p12_password})`:
  key EC P-256 baru → CSR → sign oleh root CA (EKU **clientAuth**) →
  `openssl pkcs12 -export` menghasilkan `.p12` (key + cert + CA, password
  opsional). File di `<ca_dir>/clients/<slug>.{key,crt,p12}`; slug
  deterministik (`clientCertSlug`: lowercase, karakter aman saja).
- Hanya berlaku bila CA sudah siap (`ensure()`); fail-closed dengan pesan jujur.
- **Pembaruan status (2026-12-19, docs/127)**: batasan di atas berlaku untuk
  Dart sebelum 3.13. Dart 3.13+ mengekspos `HttpRequest.certificate` dan
  `HttpServer.bindSecure(requestClientCertificate: true)`, sehingga enforcement
  mTLS sekarang **implemented (opt-in)** via config `api.mtls: true` — lihat
  [127-MTLS-ENFORCEMENT-2026-12.md](127-MTLS-ENFORCEMENT-2026-12.md). Catatan
  historis di atas dipertahankan sebagai arsip, bukan kontrak HEAD.

## 3. Endpoint baru (semua fail-closed 501 bila provider belum di-wiring)

| Method | Path | Auth | Isi |
|---|---|---|---|
| GET | `/v1/tls/status` | bearer/cookie | Metadata agregat: enabled, hostname, tls_port, kedaluwarsa CA/leaf + sisa hari, client_certs on/off |
| GET | `/v1/tls/clients` | bearer/cookie | Daftar sertifikat klien (slug + kedaluwarsa; TANPA key/p12) |
| POST | `/v1/tls/clients` | bearer/cookie | Terbitkan klien: body `{device_id, password?, days?}` → `{p12_base64, crt_pem, ...}` |
| POST | `/v1/tls/clients/mobileconfig` | bearer/cookie wajib | Profil iOS gabungan root CA + identitas klien PKCS#12; response berupa plist mentah, bukan JSON |
| GET | `/v1/tls/mobileconfig` | **publik** (pra-trust, setara `/v1/tls/ca`) | Profil iOS root CA saja |

`api.client_certs: false` (default) → lister/issuer null → 501.

## 4. Profil iOS & PKCS#12

- `buildIosMobileconfig({caPem})` — XML plist deterministik (UUID payload
  konstanta, tanpa random), payload `com.apple.security.root`, DER dari
  `pemToDerBase64` (murni). Content-Type
  `application/x-apple-aspen-config`.
- `LocalCaManager.clientMobileconfig` menambahkan payload
  `com.apple.security.pkcs12` bila identitas klien diminta. Endpoint POST
  mengembalikan plist mentah dengan `application/x-apple-aspen-config` dan
  `X-Content-Type-Options: nosniff`; client GUI tidak JSON-decode response.
- `.p12` via `pkcs12ExportArgs` (openssl) — bundel identitas untuk import
  manual; password opsional (default kosong).
- Unduhan `.p12` dan `.mobileconfig` di GUI: conditional import
  (`p12_download.dart`) — web via anchor `package:web` (atribut `download`;
  data URI via anchor tidak diblokir, bukan navigasi top-level), IO via file
  sementara (chmod 600 best-effort, path ditampilkan). Profil klien hanya
  melewati variabel lokal untuk download; tidak disimpan di state, ditampilkan,
  atau disalin ke clipboard.

## 5. GUI Security

`TlsStatusCard` (opsional — hanya tampil bila `/v1/tls/status` mengembalikan
`enabled: true`; daemon lama → kartu disembunyikan, test lama aman):

- Status: URL `https://<hostname>:<port>`, kedaluwarsa CA + leaf (sisa hari),
  margin renewal.
- Tombol: **Unduh CA (.crt)**, **Profil iOS** (launcher publik root CA),
  **Pasang CA di mesin ini** (`POST /v1/tls/install-trust`, hasil jujur
  sukses/gagal).
- **Terbitkan sertifikat klien**: nama perangkat + password .p12 opsional →
  sheet unduh `.p12` (web) / path file (IO) / salin base64.
- **Profil iOS + sertifikat klien**: memakai nama perangkat dan password yang
  sama, menampilkan konfirmasi karena profil berisi private key, lalu memanggil
  `POST /v1/tls/clients/mobileconfig` dan mengunduh plist. Error tidak
  menampilkan body respons yang berpotensi sensitif.
- String lama kartu tetap literal bahasa Indonesia; delapan string mobileconfig
  baru memakai kunci ARB `id`/`en` beserta getter generated yang berparitas.

## 6. Wiring

- `tiko_config.dart`: `api.client_certs` (default false) — 3 lokasi standar.
- `HttpApiServer`: 4 provider injectable baru (`tlsStatusProvider`,
  `clientCertsLister`, `clientCertIssuer`, `mobileConfigProvider`).
- `agentd`: semua provider diwiring ke `LocalCaManager` saat `api.tls` on;
  issuer/lister hanya bila `api.client_certs` juga on.
- Flutter: `TlsStatus.tryFromMap` (null-toleran), `AgentApiClient`
  (fetchTlsStatus fail-soft null pada 501, installTrustedCa, issueClientCert,
  fetchClientMobileConfig untuk plist mentah, URL publik), `app_state` menambah
  `client.fetchTlsStatus()` ke admin refresh (`results[20]`), `SecurityPage`
  menerima `tlsStatus` + callback, dan `TlsStatusCard` meneruskan callback
  mobileconfig ke `app_state`.

## 7. Verifikasi

- `packages/tiko_runtime/test/local_ca_test.dart`: helper murni docs/83
  (slug, PEM→DER, plist escape, ext clientAuth, argumen pkcs12) + round-trip
  issuance klien (crt+p12 dibuat, list terisi, CSR dibersihkan) + status
  agregat — skip jujur bila openssl tidak ada.
- `packages/tiko_runtime/test/tiko_config_tls_test.dart`: knob
  `client_certs` + default.
- `packages/agent_gateway/test/http_api_tls_test.dart`: status 501/200/401,
  mobileconfig 200 publik/501, clients 501/200/400, issuer sukses.
- `apps/agent_flutter/test/tls_status_card_test.dart`: kartu hilang saat
  null, tampil + tombol, install gagal → pesan jujur, issuance → sheet .p12,
  validasi device_id kosong tanpa memanggil callback, konfirmasi batal/lanjut
  mobileconfig, dan isi plist tidak dirender.
- `apps/agent_flutter/test/tls_mobileconfig_api_client_test.dart`: request
  POST/auth/body, response plist mentah, dan validasi `device_id`/`days`.
  Test Flutter baru ini perlu diverifikasi melalui CI; sandbox tidak memiliki SDK.

## 8. Batasan yang jujur

- Enforcement mTLS di gateway: **Implemented (opt-in, Dart 3.13+)** via
  `api.mtls: true` — lihat docs/127; catatan §2 tentang keterbatasan dart:io
  adalah arsip historis.
- Profil publik `GET /v1/tls/mobileconfig` hanya membungkus root CA.
  Identitas klien iOS tersedia melalui profil gabungan ter-autentikasi
  `POST /v1/tls/clients/mobileconfig` (root CA + PKCS#12); enforcement mTLS
  pada gateway implemented opt-in via `api.mtls` (docs/127).
- Listener HTTPS tetap tidak di-bind di unit test gateway (butuh sertifikat
  nyata) — tervalidasi via round-trip openssl + CI smoke.
