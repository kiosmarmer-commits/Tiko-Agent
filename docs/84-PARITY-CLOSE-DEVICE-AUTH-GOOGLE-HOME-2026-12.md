# 84 — Penutupan Paritas: Device Auth PoP, Identitas Mobileconfig, Google Home SDM, Wiring TTS GUI (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Batch penutupan sisa item Partial/ditunda yang bisa dikerjakan di repo
(tanpa host/build). Konvensi tetap: additive-only, fail-closed, opt-in
default-off, tanpa dependensi baru, test deterministik. Item yang HANYA
butuh dijalankan di host/staging (GAP-6 LongMemEval, GAP-7 dataset
distilasi, baseline token, pengukuran knob optimasi, QA perangkat nyata,
app review Meta/TikTok) tetap dibuka dan didokumentasikan jujur di §6.

## 1. Verifikasi tools docs/28 — sudah implemented (koreksi status)

Empat tool yang sebelumnya berlabel deferred kini implemented penuh dan
terverifikasi di source + test:

| Tool | Registrasi | Test |
| --- | --- | --- |
| `notify_push` | `tiko_runtime.dart` (`NotifyPushTool`) | `deferred_tools_test.dart` |
| `ocr_local` | `tiko_runtime.dart` (`OcrLocalTool`) | idem |
| `calendar_ics` | `tiko_runtime.dart` (`CalendarIcsTool`) | idem |
| `upload_webdav` | `tiko_runtime.dart` (`UploadWebdavTool`) | idem |

Semua fail-closed env-gated (`SsrfGuard` + client injektif + skrip
tesseract palsu). docs/28 sudah memperbarui statusnya sendiri.

## 2. TLS follow-ups docs/82-83

### 2.1 Profil iOS dengan identitas klien (mobileconfig gabungan)

`buildIosMobileconfig` (`tiko_runtime/local_ca.dart`) kini menerima opsional
`clientP12Base64` + `clientP12Password`: bila diisi, satu payload tambahan
`com.apple.security.pkcs12` (identitas klien berisi KEY PRIVAT + sertifikat)
ikut dibungkus, UUID konstanta `5449-4B4F-4944-454E-41` (deterministik).
`LocalCaManager.clientMobileconfig({deviceId, days, p12Password})` menerbitkan
sertifikat klien lalu mengembalikan profil gabungan; gagal → `StateError`
(fail-closed, gateway menerjemahkan jadi 502).

Endpoint baru: **`POST /v1/tls/clients/mobileconfig`** (auth WAJIB — payload
membawa key privat; 400 device_id kosong; 501 bila `api.client_certs` off;
StateError → 502). Profil root-CA-only `GET /v1/tls/mobileconfig` tetap
publik/pra-trust seperti docs/83. Wiring agentd lewat provider
`clientMobileConfigProvider`.

Wiring GUI Flutter (source; verifikasi Flutter/device QA tetap host-only):
`AgentApiClient.fetchClientMobileConfig` mengirim body ter-encode JSON dan
mengembalikan response plist mentah tanpa `jsonDecode`; `SecurityPage` dan
`TlsStatusCard` meneruskan callback dari `app_state`. Tombol profil klien
meminta konfirmasi, memvalidasi `device_id`, lalu memanggil helper unduhan
web/IO. Isi profil tidak disimpan di state, ditampilkan, atau disalin; error
endpoint sensitif ditampilkan sebagai pesan generik. Test API client dan widget
telah ditambahkan untuk path ini.

### 2.2 Fallback Linux non-Debian di `_installTrustedCa`

`apps/agentd/bin/agentd.dart`: jalur Linux kini mencoba
`update-ca-certificates` (Debian/Ubuntu) lebih dulu; gagal → mencoba
`update-ca-trust extract` (Fedora/RHEL/openSUSE, anchor di
`/etc/pki/ca-trust/source/anchors/`); keduanya gagal → pesan jujur
berisi kedua error + rujukan langkah manual docs/82 §5 (fail-closed,
tanpa perubahan perilaku macOS/Windows).

## 3. Device auth proof-of-possession (padanan mTLS, docs/83 §8)

**Pembaruan status (2026-12-19, docs/127)**: keterbatasan dart:io di bawah
berlaku untuk Dart sebelum 3.13. Dart 3.13+ mengekspos `HttpRequest.certificate`
sehingga enforcement mTLS di listener sudah implemented (opt-in `api.mtls`) —
PoP di bawah tetap dipakai sebagai faktor autentikasi aplikasi, bukan pengganti
mTLS. **Batasan jujur historis**: dart:io tidak mengekspos sertifikat peer pada
`HttpRequest` (dart-lang/sdk#23077), sehingga enforcement TLS-layer
dibandingkan di sisi klien tertahan. Sebagai padanan fungsional di lapisan
API, kepemilikan key privat klien (docs/83) kini diverifikasi per sesi:

- `LocalCaManager.issueChallenge({deviceId})` — nonce 32 byte sekali-pakai,
  in-memory, TTL 300 s, cap 256 (prune oldest). Challenge sengaja TANPA auth
  (setara ServerHello): yang dijaga adalah key privat, bukan nonce.
- `LocalCaManager.verifyProof({deviceId, nonce, signatureBase64})` — nonce
  dikonsumsi sekali-pakai (replay ditolak), signature diverifikasi via
  `openssl dgst -sha256 -verify` terhadap pubkey yang diekstrak dari
  `clients/<slug>.crt` (`openssl x509 -pubkey -noout`, cache per slug).
  Any failure → false (fail-closed).
- Endpoint gateway: **`POST /v1/device/challenge`** (publik; 400 device_id
  kosong; 501 bila off) dan **`POST /v1/device/auth`** (publik — PoP adalah
  autentikasinya; 401 `invalid_proof` bila signature salah) → token sesi
  `tiko_devsession_*` berumur 10 menit, in-memory, cap 256.
- `_auth` menerima faktor ketiga: `Bearer tiko_devsession_*` tervalidasi
  terhadap kumpulan sesi aktif.

Wiring agentd: `deviceChallengeIssuer` + `deviceAuthVerifier` (aktif hanya
saat `api.client_certs` on — tanpa sertifikat klien tidak ada pubkey untuk
diverifikasi). Enklafurasi ini TIDAK menggantikan TLS: gunakan `api.tls`
(docs/82) agar challenge/signature tidak mengalir plaintext di LAN.

## 4. Wiring TTS GUI → daemon (non-goal docs/80 §2 kini ditutup)

- `AgentApiClient.synthesizeTts(text)` (`apps/agent_flutter`) —
  `POST /v1/voice/tts`; 501/404 → null (voice daemon off) → fallback.
- `PlatformVoiceEngine` (`ui/voice_service.dart`) menerima
  `daemonSynthesizer` (typedef `DaemonTtsSynthesizer`): `speak()` mencoba
  daemon dulu; bila mengembalikan audio, diputar via pemutar platform;
  gagal/tidak didukung → fallback `flutter_tts` lokal (perilaku lama
  utuh, fail-soft).
- Pemutar audio tanpa dependensi baru: conditional import
  `ui/voice_playback.dart` → web memakai `package:web`
  (`HTMLAudioElement` + data URI mp3, handler `onended`/`onerror`); platform
  non-web stub selalu `false` → flutter_tts (desktop/mobile memakai TTS
  platform lokal, docs/61 §41 tetap berlaku).
- Wiring dipasang di `app_state.dart` initState setelah `client` dibuat;
  `VoiceService.setDaemonSynthesizer` no-op untuk engine custom (test).

## 5. Google Home provider direct (SDM API)

`GoogleHomeSdmSmartHomeProvider` (`agent_gateway/smart_home.dart`) —
Smart Device Management API:

- `listDevices` → `GET /v1/enterprises/{project}/devices`; mapping trait:
  nama dari `sdm.devices.traits.Info.customName`, online dari
  `Connectivity.status == 'ONLINE'`, capabilities = trait keys, state =
  params per trait.
- `execute` → `POST /v1/enterprises/{project}/devices/{id}:executeCommand`
  dengan `{command, params}`; command wajib nama terkualifikasi SDM
  (mis. `sdm.devices.commands.OnOff.SetOnOff`) — tanpa itu →
  `ArgumentError` (fail-closed).
- Env (fail-closed, keduanya wajib): `TIKO_GOOGLE_SDM_PROJECT_ID` +
  `TIKO_GOOGLE_SDM_TOKEN`. Access token berasal dari OAuth consent user di
  luar Tiko (device access project); Tiko tidak menyimpan refresh token.
- Terdaftar di `SmartHomeTool.fromEnvironment` sebagai provider
  `google_home` (tool `smart_home`, approval-gated seperti provider lain).

## 6. Yang tetap dibuka (butuh dijalankan di host — keputusan user)

- GAP-6 LongMemEval + GAP-7 dataset distilasi (docs/24).
- Baseline token & pengukuran knob optimasi staging (docs/42 §3, docs/63 §3):
  CascadeRouter, adaptiveEffort, tool-result cache persisten, weighted
  loadbalance, semantic cache/guardrail — modul + wiring sudah ada; angka
  before/after belum diukur.
- Eval tool-plane via agent loop penuh (`McpEvalHarness`, docs/35).
- QA perangkat nyata (desktop/Android), app review Meta/TikTok (proses
  eksternal, docs/80 §5), `flutter build web` prerequisite.
