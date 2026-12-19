# 83 — Sertifikat Klien (mTLS issuance), Profil iOS/PKCS#12, GUI Status TLS — 2026-12

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.

## Status HEAD — audit 2026-12-19

Penerbitan sertifikat klien, PKCS#12, dan profil iOS tetap tersedia sesuai bagian historis di bawah. **Enforcement mTLS pada gateway belum diimplementasikan**; issuance tidak boleh dibaca sebagai bukti bahwa semua koneksi mewajibkan sertifikat klien. Lihat [status gap](63-STATUS-GAP.md#2-batasan-yang-masih-terbuka).


Status: **Implemented** (opt-in, lanjutan docs/82). Referensi: [docs/82](82-TLS-LOCAL-CA-2026-12.md), [docs/81](81-LAN-MDNS-ACCESS-2026-12.md).

## 1. Ringkasan

Tiga pelengkap fitur TLS docs/82, semua additive dan fail-closed:

1. **Issuance sertifikat klien** — identitas per perangkat (EKU `clientAuth`)
   + bundel PKCS#12 (.p12/PFX) untuk import di Windows/macOS/iOS.
2. **Profil iOS `.mobileconfig`** — pembungkus root CA (`com.apple.security.root`)
   untuk instalasi trust satu-tap di iPhone/iPad (tetap butuh konfirmasi user).
3. **GUI status TLS** — kartu di Security: kedaluwarsa CA/leaf, unduh CA,
   profil iOS, pasang CA di mesin ini, terbitkan sertifikat klien.

## 2. Sertifikat klien (issuance)

- `LocalCaManager.issueClientCert({device_id, days, p12_password})`:
  key EC P-256 baru → CSR → sign oleh root CA (EKU **clientAuth**) →
  `openssl pkcs12 -export` menghasilkan `.p12` (key + cert + CA, password
  opsional). File di `<ca_dir>/clients/<slug>.{key,crt,p12}`; slug
  deterministik (`clientCertSlug`: lowercase, karakter aman saja).
- Hanya berlaku bila CA sudah siap (`ensure()`); fail-closed dengan pesan jujur.
- **Batasan jujur (enforcement mTLS)**: gateway dart:io TIDAK mengekspos
  sertifikat peer pada `HttpRequest` (`HttpConnectionInfo` hanya
  remoteAddress/port), sehingga pemaksaan "klien wajib sertifikat" di
  `HttpServer` belum mungkin tanpa dependensi server TLS pihak ketiga.
  Sertifikat klien saat ini dipakai untuk import di perangkat/klien yang
  mendukungnya (mis. `curl --cert`); enforcement di gateway dicatat sebagai
  **Partial** dan menunggu API dart:io. Status ini jujur di docs, bukan "done".

## 3. Endpoint baru (semua fail-closed 501 bila provider belum di-wiring)

| Method | Path | Auth | Isi |
|---|---|---|---|
| GET | `/v1/tls/status` | bearer/cookie | Metadata agregat: enabled, hostname, tls_port, kedaluwarsa CA/leaf + sisa hari, client_certs on/off |
| GET | `/v1/tls/clients` | bearer/cookie | Daftar sertifikat klien (slug + kedaluwarsa; TANPA key/p12) |
| POST | `/v1/tls/clients` | bearer/cookie | Terbitkan klien: body `{device_id, password?, days?}` → `{p12_base64, crt_pem, ...}` |
| GET | `/v1/tls/mobileconfig` | **publik** (pra-trust, setara `/v1/tls/ca`) | Profil iOS root CA saja |

`api.client_certs: false` (default) → lister/issuer null → 501.

## 4. Profil iOS & PKCS#12

- `buildIosMobileconfig({caPem})` — XML plist deterministik (UUID payload
  konstanta, tanpa random), payload `com.apple.security.root`, DER dari
  `pemToDerBase64` (murni). Content-Type
  `application/x-apple-aspen-config`.
- `.p12` via `pkcs12ExportArgs` (openssl) — bundel identitas untuk import
  manual; password opsional (default kosong).
- Unduhan `.p12` di GUI: conditional import (`p12_download.dart`) — web via
  anchor `package:web` (atribut `download`; data URI via anchor tidak
  diblokir, bukan navigasi top-level), IO via file sementara (chmod 600,
  path ditampilkan).

## 5. GUI Security

`TlsStatusCard` (opsional — hanya tampil bila `/v1/tls/status` mengembalikan
`enabled: true`; daemon lama → kartu disembunyikan, test lama aman):

- Status: URL `https://<hostname>:<port>`, kedaluwarsa CA + leaf (sisa hari),
  margin renewal.
- Tombol: **Unduh CA (.crt)**, **Profil iOS** (launcher publik), **Pasang CA
  di mesin ini** (`POST /v1/tls/install-trust`, hasil jujur sukses/gagal).
- **Terbitkan sertifikat klien**: nama perangkat + password .p12 opsional →
  sheet unduh `.p12` (web) / path file (IO) / salin base64.
- String UI literal bahasa Indonesia (l10n menyusul) — tidak menyentuh file
  generated.

## 6. Wiring

- `tiko_config.dart`: `api.client_certs` (default false) — 3 lokasi standar.
- `HttpApiServer`: 4 provider injectable baru (`tlsStatusProvider`,
  `clientCertsLister`, `clientCertIssuer`, `mobileConfigProvider`).
- `agentd`: semua provider diwiring ke `LocalCaManager` saat `api.tls` on;
  issuer/lister hanya bila `api.client_certs` juga on.
- Flutter: `TlsStatus.tryFromMap` (null-toleran), `AgentApiClient`
  (fetchTlsStatus fail-soft null pada 501, installTrustedCa, issueClientCert,
  URL publik), `app_state` menambah `repo.fetchTlsStatus()` ke admin refresh
  (`results[20]`), `SecurityPage` menerima `tlsStatus` + callback.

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
  validasi device_id kosong tanpa memanggil callback.

## 8. Batasan yang jujur

- Enforcement mTLS di gateway: **Partial** (lihat §2) — issuance penuh,
  pemaksaan menunggu dukungan dart:io.
- Profil iOS hanya membungkus root CA; identitas klien iOS via import .p12
  manual (profil pkcs12 menyusul bila dibutuhkan).
- Listener HTTPS tetap tidak di-bind di unit test gateway (butuh sertifikat
  nyata) — tervalidasi via round-trip openssl + CI smoke.
