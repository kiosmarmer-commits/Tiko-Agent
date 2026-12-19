# 127 — Enforcement mTLS pada listener gateway

**Status:** Implemented (opt-in, Dart) — audit 2026-12-19 working tree
**Relasi dokumen:** melengkapi [82](82-TLS-LOCAL-CA-2026-12.md) (CA lokal),
[83](83-TLS-CLIENTS-MOBILECONFIG-GUI-2026-12.md) (penerbitan sertifikat klien),
[84](84-PARITY-CLOSE-DEVICE-AUTH-GOOGLE-HOME-2026-12.md) (device PoP).
Bagian lama docs/83 dan docs/84 yang menyatakan dart:io tidak mengekspos
sertifikat peer sudah usang untuk Dart 3.13+; baca bagian pembaruan di bawah.

## 1. Masalah yang diselesaikan

Sebelumnya sertifikat klien hanya dipakai untuk issuance, PKCS#12, profil iOS,
dan proof-of-possession di lapisan aplikasi. Listener HTTPS **tidak meminta
sertifikat klien**, sehingga tidak ada enforcement mTLS di layer transport —
klaim "mTLS ter-enforce" tidak didukung source.

Dart 3.13+ sudah mendukung API yang dibutuhkan:

- `HttpServer.bindSecure(..., requestClientCertificate: true)` — server meminta
  sertifikat klien pada handshake.
- `HttpRequest.certificate` — sertifikat peer per request (null bila tidak ada).
- `SecurityContext.setTrustedCertificates` — root CA yang dipercaya untuk
  memverifikasi rantai sertifikat klien.

`HttpServer.bindSecure` hanya bisa *meminta* sertifikat (tidak ada parameter
`requireClientCertificate`), jadi penolakan tanpa sertifikat dilakukan di
handler — fail-closed sebelum host check dan auth route apa pun.

## 2. Konfigurasi

```yaml
api:
  tls: true            # wajib; bootstrap CA + leaf via openssl
  tls_port: 8443
  client_certs: true   # penerbitan identitas klien (operator)
  mtls: true           # docs/127 — enforcement; default false
```

- `api.mtls` default **false** (opt-in). Efektif hanya saat `api.tls` aktif dan
  bootstrap CA berhasil; bila tidak, daemon mencetak warning dan mTLS tidak
  diklaim aktif.
- Klien wajib memakai sertifikat yang diterbitkan CA lokal (`POST /v1/tls/clients`
  atau `POST /v1/tls/clients/mobileconfig`, keduanya butuh auth operator).

## 3. Perilaku enforcement

Saat `api.mtls: true`:

1. Listener HTTPS di-bind dengan `requestClientCertificate: true`; konteks TLS
   mempercayai root CA lokal sehingga hanya sertifikat klien bertanda-tangan CA
   lokal yang lolos verifikasi rantai.
2. Setiap request tanpa sertifikat klien ditolak **401** dengan code
   `mtls_required` — sebelum host check, static UI, webhook, dan auth route.
3. Listener HTTP plain **dimatikan** pada mode ini agar enforcement tidak bisa
   di-bypass lewat port HTTP. (Mode non-mTLS tetap mempertahankan HTTP untuk
   akses pra-trust sesuai docs/82.)
4. Setelah gerbang mTLS lolos, autentikasi aplikasi tetap berlaku (bearer API
   key/token, device session PoP docs/84) — mTLS adalah lapisan identitas
   transport, bukan pengganti auth aplikasi.

`HttpApiServer.start()` melempar `StateError` fail-closed bila `requireMtls`
diset tanpa `securityContext` dan `tlsPort > 0`.

## 4. Entry point source

- `packages/tiko_runtime/lib/src/local_ca.dart` —
  `LocalCaManager.buildSecurityContext({trustClientCerts: true})` menambahkan
  root CA ke trust store konteks.
- `packages/agent_gateway/lib/src/http_api.dart` — field `requireMtls`, bind
  HTTPS dengan `requestClientCertificate`, gate 401 di `_handle`, listener HTTP
  plain dimatikan pada mode mTLS.
- `packages/tiko_runtime/lib/src/tiko_config.dart` — config `apiMtls`
  (`api.mtls`).
- `apps/agentd/bin/agentd.dart` — wiring `requireMtls` + warning fail-closed
  bila `api.mtls` aktif tanpa TLS.

## 5. Batas jujur

- Enforced pada listener gateway Dart saja; klien non-Dart harus tetap
  mempresentasikan sertifikat (curl `--cert --key`, browser dengan profil
  PKCS#12 docs/83).
- Verifikasi rantai dilakukan oleh TLS stack terhadap CA lokal; tidak ada
  cek revokasi (CRL/OCSP) — pencabutan identitas dilakukan dengan menghapus
  sertifikat klien dari CA dan/atau mematikan `api.mtls`.
- PoP docs/84 tetap tersedia sebagai faktor autentikasi aplikasi; bukan
  pengganti mTLS.
- Flutter/device QA (install profil di iOS/Android, curl dari LAN) tetap
  host-only.

## 6. Test

- `packages/tiko_runtime/test/local_ca_mtls_test.dart` — round-trip sertifikat
  nyata via openssl: tanpa sertifikat klien → 401 `mtls_required`; HTTP plain
  tidak terbuka; dengan sertifikat CA lokal → lolos mTLS dan auth aplikasi
  tetap enforced; `start()` tanpa context/port → `StateError`. Dilewati dengan
  pesan jujur bila openssl tidak tersedia.
- `packages/tiko_runtime/test/tiko_config_tls_test.dart` — parse `api.mtls` +
  default fail-closed.
- `packages/agent_gateway/test/http_api_tls_test.dart` — regresi endpoint TLS
  non-mTLS.
