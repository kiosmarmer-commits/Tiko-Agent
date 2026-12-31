# Changelog

Format mengikuti [Keep a Changelog](https://keepachangelog.com/id/1.1.0/) dan
[SemVer](https://semver.org/lang/id/). `apps/tiko` (CLI, saat ini 0.3.0) dan
`apps/agent_flutter` (GUI, saat ini 0.2.0) dicatat dengan nama paket bila
ritme rilisnya berbeda.

Aturan berjalan (docs/30 §4): setiap PR yang mengubah perilaku user-visible
wajib menambah entri di bagian `Unreleased`; PR internal (docs/test/CI) tidak
wajib.

## [Unreleased]

### Fixed

- **Charset UTF-8 pada SSE OpenAI-compatible**: endpoint `/v1/chat/completions` kini menulis `text/event-stream; charset=utf-8`, sehingga delta Japanese, Chinese, dan Korean tidak lagi di-encode sebagai Latin-1. Test regresi loopback mencakup ketiga aksara tersebut.

- **Mojibake Unicode pada respons provider/Flutter dan isi memori**: respons HTTP kini didecode dari byte dengan header charset yang salah tetap mempertahankan UTF-8 pada provider dan klien Flutter. Permintaan simpan hasil tidak lagi menyimpan perintah user mentah; jawaban final menjadi kandidat `pending/agent` untuk review, sedangkan pernyataan faktual/preferensi diekstrak tanpa prefix perintah.

- **Retrieval Unicode/CJK dan kurasi edit memori**: tokenizer bersama mendukung teks Japanese, Chinese, Korean, dan aksara non-Latin pada store, layered memory, pager, RAG, dan reranker; fallback SQLite kini juga berjalan saat FTS5 kosong. Tool HTTP menangani UTF-8 serta label Latin-1/ASCII yang salah, sementara charset legacy lain tetap tidak diklaim. Memory Explorer dapat mengedit fakta melalui API dengan sanitasi, status `pending`, pembaruan FTS/vektor, dan penegakan owner untuk fakta legacy.

- **Kontrak tool calling provider diperbaiki menyeluruh** — adapter OpenAI-compatible sekarang mengirim `tools`/`tool_choice` dan mempertahankan `tool_call_id`/`name` pada tool result melalui serializer bersama, termasuk OpenRouter, Mistral, MiniMax, dan adapter clone. `tool_search` memuat schema yang ditemukan ke request berikutnya dengan menghormati tool filter, parallel tool calls dikembalikan sebagai satu batch yang berkorelasi, provider non-tool tidak menerima schema maupun riwayat tool, dan kegagalan simpan memori eksplisit kini tercatat di log daemon.

- **Tools selalu tersedia untuk model di setiap turn chat** — sebelumnya ketika router memutuskan `needTools = false`, daftar tools dikirim **kosong** ke model sehingga AI sama sekali tidak bisa menggunakan tool (calc, memory_add, web_search, dsb.) dan hanya bisa menjawab teks. Kini tools selalu disertakan (subset relevansi tetap membatasi jumlahnya), dan tool inti (`tool_search`, `calc`, `memory_add`, `memory_search`, `web_search`) selalu ikut dalam subset. Termasuk test regresi.

- **System prompt kini menginstruksikan penggunaan tool memori** — model tetap mengklaim tidak bisa menyimpan memori meski tool terdaftar; system prompt kini secara eksplisit memerintahkan `memory_add` saat user meminta mengingat/menyimpan informasi, sehingga perilaku model tidak lagi bergantung pada interpretasi deskripsi tool semata.

- **Deskripsi tool memori diperjelas** — `memory_add` kini secara eksplisit mewajibkan pemanggilan saat user meminta mengingat/menyimpan informasi. Fungsi memori (`memory_search`, `memory_add`, `memory_update`) memang sudah terdaftar dan aktif di runtime; perubahan ini memastikan model benar-benar menggunakannya daripada mengklaim tidak bisa menyimpan memori.

- **Banner error provider lebih ringkas dan selalu bisa ditutup** — error JSON mentah yang sangat panjang kini diringkas (ekstrak `error.message` + potong panjang), area teks dibatasi tinggi dengan scroll internal, dan tombol tutup ditambahkan di pojok banner agar selalu terlihat dan bisa di-scroll/ditutup.

- **Tool `calc` kini diwajibkan untuk SEMUA aritmetika** — deskripsi tool sebelumnya hanya mewajibkan pemakaian untuk aritmetika non-trivial, sehingga model wajar menjawab `1+1` langsung tanpa tool. Deskripsi kini melarang jawaban hitungan mental untuk semua perhitungan, termasuk yang terlihat sederhana.

- **Tool calling Ollama native dilengkapi untuk multi-turn** — provider sebelumnya tidak mengirim `tool_calls` assistant di history dan `tool_name` di tool message, serta ID tool call bisa duplikat (`hashCode` nama). Kini history memuat `tool_calls` + `tool_name`, dan setiap tool call mendapat ID unik per indeks. Termasuk 2 test baru (history/declarations dan ID unik).

- **UI chat: pencocokan event tool lebih robust** — event completion `chat.tool` yang `call_id`/name-nya tidak cocok dengan `toolStart` sebelumnya kini fallback ke pencocokan nama lalu entri *running* paling lama, mencegah entri running bocor (jumlah alat menumpuk dan nama tool aktif terus berubah di strip proses).

- **Output tool di fallback mock kini disanitasi sebelum ditampilkan** — mock sebelumnya menumpahkan hasil tool mentah (bisa memuat tag internal `<untrusted_data>` dan output besar) sehingga bubble chat terlihat berantakan; kini hasil di-strip dari tag internal dan dipotong panjangnya (eval gate tetap valid karena isi hasil tetap echo). Ditambah sanitasi di UI chat yang strip envelope internal `<untrusted_data>` dari teks assistant, dan parse `thoughtSignature` Gemini lebih defensif (varian snake_case).
- **Fix tool calling Gemini: `thoughtSignature` kini dilestarikan** — provider Gemini sebelumnya membuang `thoughtSignature` dari response functionCall, sehingga request follow-up tool ditolak Google dengan HTTP 400 `Function call is missing a thought_signature in functionCall parts` (mis. saat tool `default_api:schedule_job`). Signature kini disimpan di `ToolCall.thoughtSignature`, diparse dari part Gemini (part-level maupun call-level), dikembalikan di part level pada request follow-up, dan dipertahankan melalui sanitasi/approval agent loop serta serialisasi `ToolCall`. Termasuk 3 test baru (parse, build follow-up, serialisasi).
- **Extended thinking legacy Anthropic & Bedrock kini opt-in (`thinking_enabled`)** — kedua provider sebelumnya otomatis mengirim `thinking.type: enabled` + budget saat reasoning effort eksplisit, padahal jalur budget manual sudah deprecated dan Claude 4.7+ menolaknya dengan HTTP 400. Kini field thinking hanya dikirim bila provider di-set `thinking_enabled: true` (default false). Termasuk test bahwa field tidak bocor saat non-aktif dan ikut terkirim saat opt-in, plus checklist audit provider stateful di docs/135 agar pola serupa dicek ulang dan tidak dikerjakan dua kali.

- **Hint khusus OpenAI kini opt-in per provider (`openai_hints`)**: preset `gemini` (endpoint OpenAI-compat Google) sebelumnya selalu mengirim field `prompt_cache_key` saat ada system prompt, sehingga Gemini API menolak request dengan HTTP 400 `Invalid JSON payload ... Unknown name "prompt_cache_key"` dan chat jatuh ke fallback mock. Audit provider menemukan field sejenis `service_tier` dan `reasoning_effort` juga berisiko ditolak backend strict bila `agent.service_tier`/`agent.reasoning_effort` di-set global. Ketiga hint kini hanya dikirim bila provider di-set `openai_hints: true` di `providers.chat.<id>` (default false) pada transport `openai_compat`, `azure`, dan `llamacpp`; transport native Anthropic/Gemini dan field native Responses API tidak terpengaruh. Termasuk test parse + wiring config dan test provider bahwa field hint tidak bocor saat non-aktif.
- **`tiko update` sekarang otomatis saat working tree kotor**: sebelumnya update ditolak dengan perintah `commit/stash dulu`. Sekarang merge memakai `git merge --ff-only --autostash` — perubahan tracked sementara di-stash otomatis dan dikembalikan sesudah merge; file untracked (config/data) tidak disentuh. Pesan error merge juga memuat petunjuk pemulihan bila autostash tertinggal. Termasuk test baru.
- **Instalasi `tiko update` kini tahan kegagalan parsial**: smoke test pada file **staged** sebelum binary lama diganti, backup + **rollback lintas biner** bila install/smoke terpasang gagal, chmod `+x` eksplisit, fallback rename untuk Windows, **lock cross-process** terhadap update paralel, smoke daemon loopback best-effort, dan hint PATH bila prefix belum di PATH. Termasuk test rollback dan lock contention.

### Added

- **Stream idle timeout yang bisa dikonfigurasi + error deskriptif**: chat streaming yang tidak menerima chunk SSE dalam 3 menit sebelumnya gagal dengan error mentah Dart SDK `TimeoutException: No stream event`. Sekarang timeout berubah menjadi `LlmError` berkode `stream_idle_timeout` dengan pesan dan saran perbaikan yang jelas, dan setiap provider mendukung knob config `stream_idle_timeout_sec` (detik) untuk model lokal yang lambat (ollama di CPU, model masih loading, atau context besar). Diterapkan pada transport `openai_compat`, `openai_responses`, `azure`, dan `llamacpp` beserta test loopback server yang menggantung dan test parse config.
- **Provider error UX di chat + katalog model otomatis**: event `provider.fallback` dari daemon kini memunculkan banner error di halaman chat yang menjelaskan provider gagal, error terakhir, dan jawaban fallback — beserta aksi ganti model, ganti provider, coba lagi, dan download model. Endpoint baru `GET /v1/providers/models` mengembalikan katalog model SEMUA provider terkonfigurasi (discovery live dengan cache yang sama) sehingga picker provider/model di header chat tergrup per provider tanpa input manual; snapshot `/v1/providers` kini memuat `model` dan `can_pull` per provider. Aksi `POST /v1/providers/<id>/models/pull` men-download model via `ollama pull` dengan guard fail-closed: hanya provider Ollama ber-base_url loopback, nama model divalidasi regex, argv tanpa shell, timeout 10 menit, dan cache katalog diinvalidasi setelah pull. Termasuk test endpoint gateway (8 kasus) dan test guard runtime (7 kasus) beserta l10n ID/EN.
- **Release-channel self-update (`tiko update`)**: instalasi binary kini bisa update mandiri tanpa git clone — auto-detect mode source (compile dari repo) vs mode release (unduh biner dari GitHub release latest via API); mode release memverifikasi SHA256 exact (+ provenance opsional `--verify-provenance`), ESTOP sebelum mutasi, smoke test staged, install atomik dengan rollback, dan opsional ekstraksi `tiko-web-ui.zip` ke `<prefix>/share/tiko-web`. Flag `--release` memaksa mode release. Modul `release_update.dart` + test loopback HTTP server (sukses, checksum mismatch, up-to-date, API gagal, dry-run, zip-slip protection).
- **Web UI di self-update & installer release + log JSON opsional**: `tiko update` kini mencoba build Web UI bila Flutter SDK tersedia (fail-soft; tanpa Flutter diarahkan ke bundle `tiko-web-ui.zip` dari release); installer release (`scripts/install.sh`) mengunduh, memverifikasi SHA256, dan mengekstrak `tiko-web-ui.zip` ke `<prefix>/share/tiko-web` beserta hint `WEB_ROOT` (kegagalan unduh/verifikasi/ekstraksi tidak membatalkan biner); log error API dan event startup daemon mendukung `TIKO_LOG_FORMAT=json` (JSON Lines dengan metadata saja, tanpa body/secret). Foreground service Android belum diimplementasikan: project native Android tidak di-check-in di repo (di-generate saat build CI) sehingga memerlukan perubahan native terpisah yang tidak dapat diverifikasi di lingkungan build ini.
- **Runbook troubleshooting & rollback config dari GUI**: docs/134 merangkum gejala→penyebab→solusi dari insiden nyata (web UI 404, port orphan, error simpan provider); endpoint baru `GET /v1/providers/config/revisions` dan `POST /v1/providers/config/rollback`; section "Riwayat revisi config" di Provider Manager dengan aksi rollback berkonfirmasi (commit actor `rollback`, riwayat append-only) beserta l10n ID/EN.
- **Test E2E daemon start**: `daemon_manager_start_test.dart` memverifikasi penolakan `port_in_use` dengan endpoint sehat palsu di loopback, termasuk jaminan tidak ada lock/proses baru saat start ditolak.
- **Kenyamanan daemon & bundle Web UI release**: flag `tiko daemon start|restart --open-browser` untuk auto-membuka browser (default tetap tidak auto-buka); `/v1/status` kini memuat `web_ui {available, url}` agar CLI/monitor membedakan API sehat dari UI tersedia; error API dicatat ke `daemon.log` (`[api:error] method path -> status code`) tanpa body/secret; release workflow membundel `tiko-web-ui.zip` (build Web di job linux + attestation SLSA) agar instalasi release tidak memerlukan Flutter SDK lokal.
- **Ganti provider default langsung dari GUI (GUI-P3)**: Provider Manager kini
  memiliki tombol "Jadikan provider default" pada setiap provider non-default.
  Tombol memanggil endpoint baru `POST /v1/providers/config/default` yang
  menulis `providers.default_chat` secara atomik dengan revisi (target harus
  terdefinisi dan enabled), lalu UI mencoba hot-reload agar berlaku tanpa
  restart. Selector provider/model per-sesi di header chat tetap tersedia.
- **Production readiness: durable run fail-closed dan OTLP retry**: store agentic yang corrupt atau gagal ditulis tidak lagi menghasilkan status run palsu; resume/replay langsung ditolak saat state tidak persisten. Exporter OTLP kini memakai retry terbatas, antrian bounded, validasi HTTP status, dan counter kesehatan melalui `GET /v1/insights`. Chat mid-loop resume, live production eval/staging, governance formal, dan physical-device QA tetap menjadi batas yang dicatat dengan jujur.
- **Agentic reliability, console, dan guardrails (docs/132)**: run/checkpoint/trace/guardrail/evaluation disimpan atomik, plan-execute dapat di-resume tanpa plan ulang, chat dapat di-replay dengan linkage `replay_of`, endpoint `/v1/agentic/runs*` serta console **Runs** menampilkan observability, dan pipeline input/output/tool/permission mencatat keputusan tanpa raw payload. Governance evaluation ikut dimirror; Flutter verification untuk perubahan ini tetap host-only.
- **Smart-home real-time, approval, dan automasi perangkat (docs/131)**: REST execute kini memakai approval broker yang sama, event Home Assistant/eWeLink dan polling fallback dinormalisasi ke runtime/Flutter, GUI memiliki detail/full state yang disamarkan serta quick control, dan rule durable mendukung trigger perangkat/cron untuk notifikasi, AI, atau command perangkat. Endpoint automasi CRUD/run dan tes integrasi/widget ditambahkan; QA kredensial/provider nyata tetap host-only.
- **File safety terpadu dan I/O file besar (docs/130)**: policy sensitif-file dan `.tiko/` kini konsisten pada tool file, artifacts, dan aksi file Termux; move/delete folder, checkpoint/undo, permission/capability, serta kartu file Flutter sudah ter-wire. Read/preview/hash/diff/artifacts menggunakan streaming atau batas memori dan varian asynchronous agar file besar tidak selalu dimuat utuh; batas dan fail-open checkpoint didokumentasikan eksplisit.
- **Full AST untuk file Dart di `code_context`/`code_search` (docs/129, Fase 1)**: file `.dart` kini di-index dengan `package:analyzer` — simbol/referensi dari node AST (komentar & string literal tidak menghasilkan noise), call graph dari invoke aktual dengan caller `<top-level>` untuk invoke top-level, dan region chunking yang mengenali signature multi-baris. `agent_tools` menambah dependency `analyzer: ^12.1.0` (pure Dart, sudah di lock workspace) dan constraint SDK menjadi `^3.9.0`. Bahasa non-Dart tetap AST-lite; callee belum di-resolve semantik; tree-sitter multi-bahasa menjadi Fase 2. Test AST baru ditambahkan dan ekspektasi graph/region yang berubah disengaja diperbarui.
- **Enforcement mTLS opt-in dan scheduler DLQ (docs/127, docs/128)**: config
  `api.mtls: true` (butuh `api.tls`) mem-bind listener HTTPS dengan
  `requestClientCertificate: true`, menolak request tanpa sertifikat klien
  (401 `mtls_required`), dan mematikan HTTP plain anti-bypass. Scheduler kini
  memiliki dead-letter queue durabel: payload delivery gagal permanen
  dipertahankan dengan endpoint `GET /v1/jobs/dead-letters`,
  `POST /v1/jobs/<id>/dead-letter/replay` (runId/idempotency key sama), dan
  `POST /v1/jobs/<id>/dead-letter/discard`. Exactly-once end-to-end tetap
  tidak diklaim tanpa sink transaksional. Test round-trip sertifikat nyata
  (openssl) dan test DLQ store/HTTP ditambahkan; dokumentasi docs/00, docs/05,
  docs/63, docs/83, docs/84 diperbarui.
- **Kontrol scheduler DLQ di Flutter (docs/133)**: halaman Automations kini
  menampilkan entri dead-letter queue beserta output/error, konfirmasi replay
  dan discard, busy state, refresh snapshot, serta fallback untuk daemon lama
  yang belum menyediakan DLQ API. Replay tetap at-least-once dan exactly-once
  end-to-end tidak diklaim. Test repository/widget ditambahkan; verifikasi
  Flutter analyze/test/build tetap memerlukan SDK host.
- **Perbaikan wiring GUI lanjutan**: snapshot provider kini menggabungkan
  dedicated presets endpoint dengan fallback, snapshot plugin menggabungkan
  MCP health saat admin refresh dengan fallback, dan TLS Security memiliki
  alur konfirmasi serta unduhan aman untuk profil iOS gabungan melalui
  `POST /v1/tls/clients/mobileconfig` dengan kunci ARB `id`/`en` untuk string
  barunya. Isi plist tidak disimpan di state, ditampilkan, atau disalin. Test
  repository/API client/widget ditambahkan;
  verifikasi Flutter tetap memerlukan SDK/CI dan QA perangkat nyata.
- **Wiring dan dokumentasi menyeluruh (docs/00, docs/63)**: A2UI host
  create/update dengan snapshot restart-safe dan cleanup state, Kanban REST
  mutations beserta kontrol Flutter ter-lokalization, STT multi-provider dengan
  inbound WhatsApp/Discord, attachment `send_file` per channel, adapter vision
  LLM generik, serta validasi HTTPS untuk remote connection. Indeks dokumen
  dinormalisasi `01`–`126`; gap yang belum implemented dicatat eksplisit.
  Verifikasi Flutter memerlukan Flutter SDK host.
- **GUI wiring governance, device PoP, TTS catalog, dan asset publish**: halaman
  governance memuat snapshot serta aksi incident/evaluation; device auth memakai
  signature eksternal; katalog TTS read-only dengan retry; asset publish memakai
  konfirmasi publik, MIME allowlist, dan alur download yang ada. Audit GUI juga
  otomatis dimuat saat halaman dibuka. Verifikasi Flutter tetap memerlukan SDK.
- **AI governance draft controls (docs/126)**: risk register, system/model inventory, incident and evaluation ledgers dengan cross-process lock, CLI `tiko governance*`, serta endpoint `/v1/governance*` untuk snapshot, init admin, incident, dan evaluation. Artifact default berstatus draft tanpa klaim compliance; monitoring produksi dan retensi otomatis tetap terbuka.
- **Penutupan gap retrieval, memori, keamanan, dan planning (docs/125)**: provider keyless pelengkap, cache semantik kosinus + backend ringkasan rekursif, spotlighting/datamarking dan output rail, plan-execute-verify-replan dengan self-refine, retry cap/full jitter, korpus retrieval/tool-use dengan skor gabungan, serta attestasi SLSA desktop di CI. Validasi provider/perangkat/staging nyata tetap dicatat sebagai pekerjaan host.
- **Balasan suara WhatsApp & Discord (docs/89, knob `voice.reply_voice`
  yang sama dengan docs/86)**: WhatsApp Gateway kini bisa mengirim balasan
  audio (upload media multipart → pesan `type: audio`; LRU voice dari
  webhook `voice`/`audio`) dan Discord Gateway mengirim attachment audio
  (`files[0]` + `payload_json`; deteksi voice `MESSAGE_CREATE` yang sebelumnya
  dibuang diam-diam karena content kosong) — semua fail-open ke teks,
  default off; + baseline token deterministik `tiko token-baseline`
  (175 tools ≈ 23.865 token) tercatat di docs/89 §5.
- **Wiring eval GAP-6/7 (docs/88)**: `tiko eval memory --questions q.jsonl`
  (subset LongMemEval via runLongMemEval, fail-closed tanpa provider) dan
  `tiko eval distill --trajectory t.jsonl --out d.jsonl` (dataset
  harness-aware-stepwise-v1; korup dilewati jujur) — menutup checklist
  docs/63 §3.
- **Buku besar tim lanjutan (docs/87, semua default off)**: menutup backlog
  docs/85 §2.3 — persistensi lintas-run (`agent.team_ledger_persist`: JSON
  atomik di dataDir + seed `[run sebelumnya]` bounded, fail-open terhadap
  store korup), kurasi blok buku besar via LLM murah sebelum prompt re-plan
  (`agent.team_ledger_curate`, gagal → blok mentah, event
  `team.ledger_curated`), dan `team_ledger` sebagai kandidat auto-tune
  (`autotune.team_ledger`, heuristik sinyal sama dengan team_replan,
  operator selalu menang). 10 test baru.
- **Balasan suara per-channel (docs/86, default off `voice.reply_voice`)**:
  menutup sisa gap voice docs/23 §5b.6 untuk Telegram — chat yang pesan
  terakhirnya suara/audio kini menerima balasan sebagai audio (`sendAudio`)
  yang disintesis provider TTS dari config `voice:` (`voice.tts_provider`),
  dengan cap `reply_voice_max_chars` (200..4096) dan fallback teks fail-open
  (gagal TTS/kirim tidak pernah menghilangkan balasan). Inbound STT, GUI,
  dan voice loop tidak diubah.
- **Buku besar tim ala Magentic-One (docs/85, default off `agent.team_ledger`)**:
  orkestra tim kini mencatat progres run secara deterministik tanpa LLM —
  fakta dari output node sukses (snippet 200 char, maks 20, terbaru menang)
  dan daftar kegagalan (maks 10) disuntikkan ke prompt node berikutnya serta
  prompt re-plan (`--- BUKU BESAR TIM ---`), sehingga anggota tim punya
  konteks progres yang sama tanpa membaca seluruh blackboard; event
  `team.ledger_updated` + statistik `ledger_stats` di hasil run; subteam
  nested mewarisi knob (ledger per run). Melengkapi mailbox/re-plan/subteam
  (docs/58); profil autopilot ikut menyalakannya. Satu-satunya gap sisa dari
  5 rekomendasi riset 56 proyek GitHub — 4 lainnya terverifikasi sudah
  implemented (docs/85 §1).

### Fixed

- **CI macOS tidak lagi memblokir PR**: job `Flutter desktop build (macos)` di ci.yml kini hanya berjalan di push main/schedule (`if: github.event_name != 'pull_request'`) karena cancellation runner karena kuota tetap menandai run gagal walau `continue-on-error` aktif. Build macOS release tetap di release.yml.
- **Daemon start false positive & resolusi path**: `tiko daemon start` kini menolak lebih awal dengan aksi `port_in_use` bila port sudah dipakai proses lain (lock absen/stale) dan memverifikasi proses spawn masih hidup sebelum melaporkan `running: true`; `TIKO_CONFIG` fallback ke repo root bila config tidak ditemukan di cwd; `_findWebRoot` menambah kandidat `build/web` untuk daemon yang di-start dari `apps/agent_flutter`.
- **Validasi API key provider lokal dan error simpan GUI**: provider dengan
  `base_url` loopback/private (Ollama/LM Studio lokal, `openai_compat`
  tanpa autentikasi) tidak lagi ditolak saat disimpan karena "butuh API
  key". Null-assertion di `app_state` saat simpan konfigurasi provider
  dihapus agar error daemon yang sebenarnya ditampilkan ke user, bukan
  pesan "Null check operator used on a null value". Empat test manager
  ditambahkan; file l10n generated diperbarui manual karena Flutter SDK
  host tidak tersedia di lingkungan build.
- **Hardening installer dan release (step 1–4)**: installer release kini mewajibkan checksum exact untuk `tiko` dan `agentd`, mendukung verifikasi provenance SLSA opsional, serta menolak artifact/platform yang tidak lengkap. Release workflow memvalidasi manifest, membundel desktop, menandatangani APK Android, dan menerbitkan checksum serta attestation. Root installer menghormati `--no-path`, memakai timeout unduhan, smoke test staging/daemon, rollback binary, pin SHA-256 Dart SDK, dan audit dependensi strict sebelum compile.
- **Setup platform, validasi koneksi, dan cookie HTTPS (step 5–7)**: Termux memisahkan CLI/API dari build Web opsional, desktop CI tidak menyematkan path workspace, validator API base URL digunakan bersama oleh startup/Settings/state dengan pengecualian emulator Android, dan cookie LAN non-loopback hanya diterbitkan melalui HTTPS dengan atribut `Secure`.

### Removed

- **Hapus `POST /v1/confirm`** (tindak lanjut docs/75): endpoint legacy
  konfirmasi approval tidak dipakai klien mana pun; kini 404. Gunakan
  `POST /v1/approvals/<id>`.

### Added

- **Device auth proof-of-possession + identitas mobileconfig + Google Home
  SDM + wiring TTS GUI (docs/84)**: endpoint `POST /v1/device/challenge` +
  `POST /v1/device/auth` (nonce sekali-pakai TTL 300 s, verifikasi
  signature `openssl dgst -sha256 -verify` terhadap pubkey sertifikat
  klien, sesi `tiko_devsession_*` 10 menit sebagai faktor ketiga `_auth`;
  padanan fungsional mTLS — dart:io tidak expose peer cert);
  `POST /v1/tls/clients/mobileconfig` (auth wajib) menyajikan profil iOS
  gabungan root CA + payload `com.apple.security.pkcs12` (identitas klien);
  fallback Linux non-Debian `update-ca-trust` di `_installTrustedCa`;
  GUI kini mencoba daemon TTS `POST /v1/voice/tts` dengan fallback
  `flutter_tts` (pemutar web via `package:web`, tanpa dependensi baru);
  provider `google_home` (SDM API, env `TIKO_GOOGLE_SDM_PROJECT_ID` +
  `TIKO_GOOGLE_SDM_TOKEN`, fail-closed) di tool `smart_home`.
- **Sertifikat klien + profil iOS + GUI status TLS (docs/83)**: issuance
  identitas per perangkat (EKU clientAuth, PKCS#12/.p12, slug deterministik)
  via `POST /v1/tls/clients` (auth; opt-in `api.client_certs`), list
  `GET /v1/tls/clients`, status agregat `GET /v1/tls/status` (kedaluwarsa
  CA/leaf + sisa hari), profil iOS `GET /v1/tls/mobileconfig` (publik,
  pra-trust, root CA saja), kartu GUI Security (status + unduh CA + pasang
  di mesin ini + terbitkan klien, hanya tampil bila api.tls aktif) —
  enforcement mTLS di gateway Partial (dart:io tidak expose peer cert).
- **HTTPS dashboard via CA lokal otomatis (docs/82)**: knob opt-in
  `api.tls` / `api.tls_port` / `api.tls_ca_dir` — bootstrap CA lokal
  (EC P-256, 10 tahun) + issuance/renewal sertifikat leaf 90 hari via
  binary `openssl` (SAN `tiko.local` + localhost + IP LAN; renewal otomatis
  sisa < 14 hari), listener HTTPS tambahan `HttpServer.bindSecure`
  (HTTP tetap hidup), `GET /v1/tls/ca` publik (pra-trust, PEM root saja),
  `POST /v1/tls/install-trust` (auth + loopback-only; macOS osascript /
  Windows UAC certutil / Linux pkexec, 1 prompt admin). Fail-closed:
  openssl tidak ada → pesan jujur, HTTP tetap jalan. Revisi kebijakan:
  dependensi baru diperbolehkan bila dibutuhkan (docs/82 §2).
- **Akses dashboard LAN via nama — mDNS `tiko.local` (docs/81)**: Host/Origin
  allowlist opt-in (`api.allowed_hosts` + env `API_ALLOWED_HOSTS`), bind
  non-loopback kini fungsional (IP LAN milik mesin diizinkan), gerbang
  cookie UI `api.ui_cookie_lan` (default false — perangkat LAN memakai
  bearer token), dan mDNS responder pure-Dart tanpa dependency baru
  (`api.mdns` + `api.mdns_hostname`, announce + jawab query A, best-effort
  fail-honest). Semua default fail-closed; tanpa config perilaku lama.
- **Asset host internal + attachment desktop + verifikasi vision (docs/80)**:
  endpoint `POST /v1/assets` + serving publik `GET /v1/assets/<sha256>`
  (opt-in `agent.assets` + `agent.assets_public_base_url`, default off;
  id = sha256 konten, dedup + integritas, mime allowlist, cap 25 MiB) —
  sumber URL publik untuk adapter Pinterest/Instagram/YouTube/TikTok;
  pemilih lampiran desktop kini dialog native OS via `Process.run`
  (zenity/osascript/PowerShell, tanpa dependency baru, validasi identik
  web/daemon); jalur vision runtime ter-verifikasi e2e
  (`vision_e2e_test.dart`) dan docs/10/63 dikoreksi (vision sudah ter-wiring).
- **Retrieval multi-hop memori + GUI insights cache (docs/79)**: tool
  opt-in `memory_multihop` (`agent.memory_multihop`, default off) —
  HippoRAG/F29 `EntityGraph` kini ter-wiring ke fakta memori aktif
  (search/status, fail-closed, tanpa LLM); kartu Insights GUI merender
  hit-rate prompt cache dan stats tool cache dari `/v1/insights`.
- **Observability optimasi + GUI Lessons (docs/78)**: `ToolResultCache`
  persisten lintas turn via injeksi `toolCacheInstance` (allowlist tetap
  fail-closed), lampiran `cache_accounting` (hit-rate prompt cache) dan
  `tool_cache` (stats) di `GET /v1/insights` + `/insights` TUI +
  `agentMonitorStatus`, dan halaman GUI **Lessons** (daftar lesson +
  distilasi ke draft skill, route Knowledge, paritas `/lessons` TUI).
- **Jembatan "Lessons → Skills" (docs/77)**: `LessonSkillBridge`
  mendistilasi lesson refleksi yang cukup diperkuat menjadi draft skill
  `lesson-<id>` di skillsRoot (deterministik, tanpa LLM, cap 25,
  fail-closed, validasi parser+validator). Opt-in otomatis via
  `agent.lesson_skills: true` di akhir `reflectOnTurn`; manual via
  endpoint `GET /v1/lessons` + `POST /v1/lessons/distill` (fail-closed 501)
  dan TUI `/lessons [distill]` (lokal + remote `TikoRemoteClient`).
- **Paritas slash command TUI (docs/76)**: enam perintah baru —
  `/insights [hari]`, `/history [n]`, `/memory <query>`, `/skills`,
  `/pause [alasan]`, `/resume` — ditangani mode lokal (`rt.*`) dan remote
  (`TikoRemoteClient.insights/memories/sessionMessages/skills/estop` baru);
  registry kini 16 perintah, formatter murni teruji.
- **Endpoint `POST /v1/listing/draft` (docs/76)**: REST untuk tool
  `listing_draft` (docs/73 jalur B) — fail-closed 501 bila
  `agent.listing_draft` off, validasi 400; halaman GUI baru
  "Listing drafts" (Advanced-only) dengan form produk → paket per platform
  + tombol deep-link posting manual; l10n id/en.

- **Audit API & wiring (docs/75)**: dua grup kapabilitas baru di
  `/v1/capabilities` — `browser` (tool browser/web terdaftar) dan
  `scheduler` (job terjadwal) — sehingga starter prompt kontekstual GUI
  (web & schedule) kini aktif; perintah `/doctor` & `/status` kini
  ditangani TUI daemon-mode via `TikoRemoteClient.doctor()` baru;
  slash command TUI satu sumber kebenaran (`SlashCommandRegistry.builtin`
  ↔ `chatCommands` ↔ teks `/help`) tanpa perintah mati di autocomplete.
- **UI/UX pengguna baru (docs/74)**: onboarding berakhir dengan CTA
  "Kirim pesan pertama" (prefill composer via draft + route chat),
  starter prompt kontekstual dari status kapabilitas (demo tanpa key,
  web, memory, schedule), kartu "Mulai di sini" di dashboard dengan
  dismiss permanen (setting baru `ui.showStarterCard`, default on),
  default `ui.advancedMode` menjadi `false` (Simple mode untuk pengguna
  baru; pengguna lama tidak terpengaruh), `tiko` tanpa argumen membuka
  setup interaktif saat config hilang (TTY) atau tips singkat exit 0
  (non-TTY tetap usage + exit 2), tombol lampirkan file workspace
  (sisip token `@file:`), tombol cheatsheet di header chat & onboarding,
  tombol "Buka log" di banner offline chat, dan tooltip istilah otonomi.
- **Meta Catalog resmi `meta_catalog` + draft listing 9 marketplace
  `listing_draft` (docs/73, default off)**: jalur A — katalog produk
  Commerce Platform Meta (`items_batch` maks 5000, harga `"<angka>
  <CURRENCY>"`, method CREATE/UPDATE/DELETE) + Marketplace Approval API
  (`approval_request`/`approval_status`), config `meta.catalog_token
  (env:VAR)|catalog_base_url|catalog_version|catalog_id|
  merchant_settings_id`, fail-closed (egress check, token ter-redaksi);
  jalur B — generator paket listing semi-otomasi (judul/deskripsi
  ter-klamp per batas karakter platform, hashtag, checklist, deep link
  form) untuk facebook_marketplace/instagram/tiktok/youtube/x/linkedin/
  pinterest/blogger/wordpress, config `agent.listing_draft: true`,
  manusia-in-the-loop (posting manual via deep link — Meta tidak
  menyediakan API posting Marketplace publik; kepatuhan ToS), state di
  `.listing_draft/`, dipasangkan dengan `content_calendar`.

- **Voice STT `speech_stt` (docs/71, default off)**: transkripsi audio →
  teks via API OpenAI-compatible (`/audio/transcriptions`, multipart) —
  melengkapi TTS fase-55; config `voice.stt_provider|stt_base_url|
  stt_api_key (env:VAR)|stt_model`, fail-closed tanpa kredensial/path
  luar workspace/>25 MiB; koreksi lanskap docs/63 (embed/RAG/RBAC/
  session-export/skills ternyata sudah implemented); default model
  vision `gpt-4-vision-preview` (pensiun) → `gpt-4o`.

- **Eval tool-plane via agent loop penuh + A-Mem semantik (docs/72)**:
  section `agent_loop_tool_plane` di `tiko eval suite --security` (7
  kasus deny/allow lewat `AgentLoop` + tool asli + egress policy, gate
  100% gabungan 3 plane); `AmemMemory` menerima embedder opsional dari
  `memory.embed` — similarity 0.5 Jaccard + 0.5 cosine untuk link/
  evolve/search, vektor persist di JSON, fallback Jaccard penuh bila
  embedder off/gagal.

- **MCP OAuth: XAA (leg-2) + validasi `iss` RFC 9207 (docs/36 §3.10 &
  §5)**: grant_type `id_jag` di config `oauth.*` — tukar ID-JAG assertion
  menjadi access token via `POST grant_type=urn:ietf:params:oauth:grant-type:id-jag`
  (cache + `expires_in` + `invalidate()`); validasi parameter `iss` pada
  redirect authorization-code (mix-up defense) — mismatch → error
  `iss_mismatch` fail-closed tanpa mem-persist token.

- **Memori A-Mem self-organizing (docs/70, default off)**: config
  `agent.memory_amem` + tool `memory_amem` (aksi add/search/related/
  stats/remove) — empat mekanisme inti paper arXiv 2502.12110 (keyword,
  context, link Jaccard dua arah, evolution) dengan scoring
  deterministik tanpa LLM, state JSON di workspace `.amem/notes.json`.

- **Lanjutan social-commerce (docs/69)**: unggah gambar LinkedIn kini
  didukung penuh via asset registration dua langkah
  (`POST /v2/assets?action=registerUpload` → PUT byte gambar → post
  `shareMediaCategory: IMAGE`; video tetap ditolak jujur — butuh
  multi-part + transcode); `social_inbox` menambah TikTok
  (Comment Management Business API: list + reply, butuh app approval)
  dan Pinterest (list komentar per pin; reply dibuat sebagai komentar
  baru pada pin yang sama — v5 tidak punya threaded reply publik,
  dijelaskan jujur di hasil dan docs).

- **Paket social-commerce untuk penjualan online (docs/69, default
  off)**: tool `social_post` — posting konten + media via API resmi 9
  platform (WordPress REST, Blogger API, LinkedIn UGC Posts, X API v2 +
  upload media, Pinterest v5, YouTube Data API multipart, Instagram
  Graph dua langkah, Facebook Pages Graph, TikTok Content Posting
  PULL_FROM_URL); tool `social_inbox` (list komentar/mention read-only +
  reply); tool `social_analytics` (insights/statistics read-only);
  tool `content_calendar` (antrean konten + jadwal ISO8601 di workspace,
  alur cron due → post → mark); tool `social_marketplace_listing`
  (draft listing Facebook Marketplace + checklist browser — tanpa API
  resmi, gerbang dua lapis `marketplace_browser` + `marketplace_ack_tos`,
  tidak pernah men-drive browser sendiri); preset OAuth platform di
  `oauth.social.<platform>` (endpoint + scope resmi, expand ke koneksi
  `social-<platform>` di layer OAuth generik docs/31). Semua default
  off dua lapis (`social.enabled` + `social.platforms.<name>.enabled`),
  fail-closed tanpa kredensial, kredensial hanya env-ref/credential
  store (token tidak pernah tampil di chat), egress + SSRF guard, HTTP
  injectable, tanpa dependensi baru. Section `social:` operator-only
  (tidak ada di whitelist config API — LLM tidak bisa menyalakan sendiri).

- **Routing lanjutan gaya Portkey Gateway (docs/67, semua default off)**:
  load-balancing berbobot (`routing.weighted_loadbalance` + `weight` per
  provider — weighted-random antar provider sehat, pin model per sesi/bot
  selalu menang, snapshot distribusi pick di status `routing.weighted_picks`);
  routing kondisional rule-based (`routing.rules` — `contains`/`regex`/
  `min_len`/`max_len`, rule pertama cocok menang, fail-open pada rule
  invalid/provider tak dikenal); retry kode status tambahan
  (`agent.retry_status_codes` — kode di luar klasifikasi lama di-retry satu
  kali via jalur backoff rate-limit sebelum fallback). Whitelist config API
  menambah `routing.weighted_loadbalance` dan `agent.retry_status_codes`.
- **Semantic cache jawaban + guardrail jalur cascade (docs/68, semua
  default off)**: `cascade.answer_cache` — prompt cukup mirip (cosine >=
  `cascade.answer_cache_threshold`, default 0.95) dilayani dari cache
  tanpa memanggil provider (dorman tanpa `memory.embed`, fail-open
  menyeluruh, FIFO + TTL, stats bebas-konten di status
  `cascade.answer_cache` + event `cascade.cache_hit`);
  `cascade.guardrails` — PromptGuard pada input (block injection → error
  jelas exit 2; sanitize → teks dibersihkan) dan output (redact
  secret/PII) pada jalur `tiko cascade`, counter di status
  `cascade.guardrails`. Agent loop sengaja tidak di-cache (jujur).

### Fixed

- **Perbaikan panel chat dan akurasi kartu file**: filter `Sesi ini` kini membaca referensi dari `text` pesan (fallback `content`), tombol tutup panel mereset state overlay, dan `changed` hanya bernilai true untuk mutasi yang selesai tanpa error. Judul Chat dan prompt Tanya agent memakai kunci ARB `id`/`en`. Validasi Flutter 3.47.5: analyze, 706 test, dan web build lulus.
- **Wiring UI/UX hasil audit (docs/61)**: plan gate kini punya permukaan
  user penuh — sebelumnya rencana `awaiting_approval` hanya bisa diputuskan
  via HTTP manual; kini CLI `tiko plans [--session K] | plans approve|reject
  <id> [--reason T]` (fail-closed, 404 → exit 1) dan GUI menampilkan seksi
  "Rencana menunggu persetujuan" di halaman Approvals (kartu waiting +
  tombol setujui/tolak + riwayat; tidak dirender bila kosong atau daemon
  lama — golden-safe); Security Center kini menampilkan status otonomi
  read-only (snapshot key `autonomy`: profil, godmode, mode izin efektif,
  kanal laporan, budget) sebagai kartu di halaman Security; feed Events
  halaman Events kini ter-update instan dari WebSocket (`AdminEventFeed`
  callback `onEvent` + dedupe sederhana) tanpa menunggu refresh admin
  ter-debounce; Mission Control menampilkan kartu "Laporan otonom terbaru"
  (`report.ready`, maks 10, type+waktu — RuntimeEvent tanpa payload,
  disajikan jujur). Batasan tetap terdokumentasi di docs/61 §3 (TTS daemon,
  attachment desktop, QA perangkat nyata, vision).

- **Hasil audit skrip (PR #390)**: godmode kini tidak lagi bisa melewati
  konfirmasi dua langkah untuk tool risk `critical` walau sesi tainted
  (regresi gate invarian docs/60 §4 + test); `eval_gate.sh` fallback live
  kini me-reset hasil offline dan menjalankan ulang task eval + benchmark
  suite secara live (konsisten docstring); listener `report.ready` baru di
  agentd (log terstruktur selalu + delivery kondisional bila event membawa
  channel/session_id, tanpa session palsu); `mission_executor` kini memancarkan
  `report.ready` juga di jalur eksepsi; `verify_deps.py` fallback latest kini
  memindai OSV (fail-closed) dan pub.dev tidak terjangkau menjadi kegagalan
  saat `--strict` (+5 test, total 20); `install.sh` checksum fail-closed
  (SHA256SUMS hilang/tanpa entri platform = batal, bukan lewati); audit
  `empty_catch` kini mendeteksi blok kosong multi-baris; audit `docs_index`
  kini memindai subdirektori docs/ dan menghitung referensi hanya dari baris
  tabel (urutan tidak di-enforce — pola index saat ini campuran); docs/60
  menambah catatan restart section `autonomy:` + status listener agentd.
- **Memex8 decay recency stabil secara numerik** (docs/57): perbaikan bug
  time bomb pada `Memex8MemoryProvider` — deret Taylor `2^x` terpotong
  divergen dan berubah tanda menjadi NEGATIF mulai umur ~10,54 half-life,
  sehingga rekaman lama di arsip hilang dari hasil search (terdeteksi CI
  2026-12-11). Kini via `math.exp` stabil + test regresi deterministik
  dengan injeksi `now`.

### Added

- **Wiring host router cascade (docs/66)**: command `tiko cascade "<prompt>"`
  (default off, `cascade.enabled` + `cascade.cheap/verifier/expensive`) —
  model murah menjawab dulu, verifier menilai, eskalasi hanya bila verdict
  `no`; fail-closed pada config error, fail-open tanpa tier mahal; event
  `cascade.answered` bebas-konten, status key `cascade` di
  `agentMonitorStatus()`, whitelist `PATCH /v1/config/agent`.
- **Section security eval (docs/65)**: `tiko eval suite --security` (default
  off) — eval guard deterministik tanpa LLM: content-plane memakai
  `InjectionEvalHarness` + korpus 40 kasus in-repo (benign + keluarga
  injeksi: override, extraction, template, jailbreak, encoded payload,
  tool invocation, exfiltration, fake system-role) dan tool-plane 17 kasus
  (`ShellPolicy`/`PathSafety`/`EgressPolicy`: destructive shell, traversal,
  egress off-allowlist, blockAll, skema non-HTTP); laporan
  `security_accuracy` + `gate_passed` wajib 100% gabungan kedua plane,
  metrik ikut perbandingan `--baseline`.
- **Wiring host token-efficiency (docs/64)**: lima knob config `agent.*`
  (semua default off, fail-closed) meneruskan modul docs/42 yang selama ini
  library-only ke runtime — `stabilize_prefix` (stabilisasi prefix prompt
  cache), `tool_result_cache` + `tool_result_cache_allowlist` (cache hasil
  tool read-only LRU+TTL; tanpa allowlist tidak ada hasil tersaji dari
  cache), `adaptive_effort` (thinking budget adaptif per turn), dan
  `cache_accounting` (ledger prompt-cache per model, snapshot hit-rate di
  `agentMonitorStatus()` key `token_efficiency`); kelima knob juga dapat
  di-patch via `PATCH /v1/config/agent` (whitelist + restart_required).
- **Autonomy profile "autopilot terjaga"** (docs/60, default off dua lapis
  `autonomy.profile` + `godmode`): satu keputusan operator menyalakan
  seluruh paket otonom — mission autopilot (budget profil), tool-maker
  auto (budget profil), SWE pipeline, plan-then-execute, orkestra tim
  penuh (re-plan/mailbox/nested/verify), autotune whitelist penuh,
  check-in proaktif, permission mode dinaikkan ke auto (deny tetap deny).
  Event `report.ready` baru untuk laporan otonom run tim + eksekusi misi.
  Sub-knob operator-only `godmode` menaikkan tool high-risk ke auto di
  gate dengan pengaman tak-bisa-dinegosiasi: deny-list kredensial
  (`secret_broker`), shell allowlist operator tetap, risk critical tetap
  konfirmasi dua langkah, counter audit `highRiskAutoAllowed`, ESTOP tetap
  menahan semua. Section `autonomy.*` operator-only (tidak di whitelist
  REST config; LLM tidak bisa menaikkan otonomi sendiri). Resolver murni
  `AutonomyProfile` — profil off = perilaku lama 100%.
- **Auto-tune heuristik fitur orkestra** (docs/59, default off dua lapis):
  lapis elevasi otomatis di atas knob operator — heuristik deterministik goal
  (multi-tahap/kolaborasi/nested/verifikasi) + riwayat run tim gagal
  meng-elevate `team_replan`/`team_mailbox`/`team_nested`/
  `team_verify_concurrent`/`plan_execute` per run/turn (in-memory, operator
  selalu menang, budget sesi + cooldown per fitur, event jujur
  `team.autotune`/`team.autotune_skipped`); tool `autotune`
  (`status`/`request`, fail-closed, hanya terdaftar bila master on) untuk
  permintaan elevasi oleh LLM.
- **Orkestra tim lanjutan** (docs/58, semua default-off): re-plan otomatis
  DAG lanjutan saat node gagal (`agent.team_replan_max`, planner dipanggil
  ulang dengan konteks sukses/gagal eksplisit); mailbox antar-peer bounded
  (tool `team_mail_send` + suntik inbox saat node mulai,
  `agent.team_mailbox`); team of teams kedalaman-1 (`agent.team_nested`,
  nested run gagal → node gagal jujur); review+verify paralel dan ekstraksi
  bukti kegagalan verifikasi di isolate (`agent.team_verify_concurrent`).
- **Menutup celah wiring tool runtime** (docs/56):
  (1) katalog forged tool persisten (`ToolForge.persistPath` →
  `data/forged_tools.json`) — tool buatan agent bertahan lintas restart dan
  dipulihkan hanya setelah lulus ulang contract tests (fail-closed, event
  `forge.restored` dengan daftar dilewati yang jujur);
  (2) tool `mcp_connect` — hubungkan server MCP baru saat runtime
  (stdio wajib sandbox, http wajib https, allowlist eksplisit wajib,
  screening/rug-pull loader yang sama) dengan persist `data/mcp_runtime_servers.json`
  dan reconnect otomatis di `startMcp`; `mcp_disconnect` menutup klien dan
  mencabut proxy tool via `ToolRegistry.unregisterWhere`;
  (3) dependency skill opt-in (`skills.auto_install_deps`, default off) —
  perintah `deps:` frontmatter SKILL.md dijalankan sekali per versi skill di
  sandbox, marker `data/skill_deps/`, event `skill.deps_installed/failed/skipped`
  jujur, tanpa pernah menggagalkan skill atau startup.

- **Circuit breaker job scheduler** (docs/55): knob `agent.job_max_failure_streak`
  (default 0 = off) — job yang gagal run berturut-turut mencapai cap di-pause
  otomatis (tidak diklaim lagi tick berikutnya), event `job.auto_paused`
  bebas-konten dengan alasan jujur, dan resume manual (`update_job paused=false`)
  mereset streak gagal. Mencegah retry tiap 20 detik tanpa henti untuk job
  yang gagal permanen; paritas dengan circuit breaker delivery yang sudah ada.

- **Prune hasil tool keep-last per tool** (docs/52): `Compactor.keepLastPerTool`
  (`agent.compactor_keep_last_per_tool`, default off) — entri eksplisit
  menggantikan jendela global untuk tool itu (contoh: `read_file: 1`,
  `search: 0`), dengan lantai keamanan hasil tool paling akhir tetap panas;
  statistik `pruned_by_tool` bebas-konten.
- **Plan-then-execute in-loop** (docs/53): `AgentConfig.planThenExecute`
  (`agent.plan_then_execute`, default off) — satu panggilan planner murah
  (auxiliary LLM bila ada) menjadi scaffold rencana bernomor sebelum loop
  ReAct untuk turn berbutuh tool; fail-open, hanya turn ber-tool yang
  dibebani overhead; observability via `AgentLoop.lastPlan`.
- **Cap slot blackboard tim** (docs/51): `Blackboard(maxSlotChars)` +
  `TeamOrchestrator(maxSlotChars)` + config `agent.team_max_slot_chars`
  (default 0 = perilaku lama). Slot besar menjadi digest jujur (kepala+ekor,
  penanda jumlah karakter terpotong); anggota tim membaca potongan penuh
  on-demand via tool read-only `team_slot_read` yang disuntik per-turn
  melalui jalur `extraTools` baru (`chatWithStatus` → `RuntimeContext` →
  `RegistryToolExecutor`).
- **Kompresi deskripsi skill/tool + benchmark gate** (docs/54):
  `compressDescription` + `ToolSpec.shortened` (deterministik, tanpa LLM);
  knob `agent.tool_desc_max_chars` (RuntimeContext) dan
  `agent.skill_desc_max_chars` (ContextBuilder), default 0 = off; test gate
  anti-regresi `token_efficiency_gate_test.dart` untuk Batch A–D.
- **Remote cloud agent** (docs/49): `TikoRemoteClient` kini membaca endpoint
  operasional gateway (`status`, `sessions`, `swarmSnapshot`, `teams`,
  `teamRun`, `cancelTeamRun`, `events`) dan perintah CLI baru `tiko remote`
  (9 subcommand + `--host/--token/--allow-insecure/--follow/--limit`) —
  token wajib, http ke host non-loopback ditolak tanpa `--allow-insecure`.
- **Bedrock invoke & bidirectional streaming** (docs/50): encoder eventstream
  publik (`encodeBedrockEventStreamFrame`), `BedrockProvider.invokeStream`
  untuk `invoke-with-response-stream` (chunk base64 per model family +
  `amazon-bedrock-invocationMetrics`), dan `BedrockBidirectionalSession` +
  `buildBidirectionalUri` (presigned SigV4) untuk WebSocket dua arah
  `invoke-with-bidirectional-stream`; fail-closed terhadap frame korup.
- **A2A fine-grained streaming & progres swarm live** (docs/48):
  `A2aHttpServer.fineGrainedHandler` + `A2aProgressSink` memancarkan progres
  real-time (tool start, delta teks ter-buffer, fase) via SSE
  `message/stream` dan replay `tasks/resubscribe`; `tiko a2a` meneruskan
  `onTextDelta`/`onToolStart` dari turn agent. Papan Swarm/Mission Control
  kini menampilkan tool live per-node (`SwarmControl.nodeProgress` →
  `current_tool`/`current_phase` di snapshot, event `team.node_progress`,
  chip progres di GUI + polling 3s). SDK: `TikoTeams.swarmRun(runId)`.

- **Kebijakan egress jaringan per-tool** (`security.egress`, opt-in):
  operator kini dapat membatasi jaringan per-tool — allowlist host
  (`http_request`/`webhook_post`/`web_search`/`feed_check`/`a2a_send_task`),
  blokir penuh satu tool (`block_all`), blokir global (`deny_hosts`), atau
  `default: deny` untuk tool tanpa rule. Kebijakan diteruskan via
  `ToolContext.egress` dan diperiksa fail-closed sebelum request keluar;
  tanpa config, perilaku tidak berubah. Lihat docs/47.
- Paritas penuh lintas transport provider AI: **Anthropic Messages** kini
  mendukung tool calling (`tool_use`/`tool_result`) dan streaming SSE
  (`/v1/messages`, capability sebelumnya diiklankan tapi belum diimplementasi);
  **Gemini generateContent** kini mendukung tool calling
  (`functionCall`/`functionResponse`), streaming SSE
  (`:streamGenerateContent?alt=sse`), embeddings (`embedContent`), system
  instruction resmi, dan perbaikan bug override model per-request.
- Reasoning seragam di kelima transport: effort canonical (`none..ultra`)
  dipetakan ke bentuk wire native masing-masing — `reasoning_effort`
  (OpenAI-compat), `reasoning.effort` (Responses), `thinking.budget_tokens`
  (Anthropic), `generationConfig.thinkingConfig.thinkingBudget` (Gemini), dan
  `additionalModelRequestFields.thinking` (Bedrock Converse).
- Preset provider baru (OpenAI-compatible): `cohere`, `perplexity`, `cerebras`.
- Discovery model universal: `AnthropicProvider` (`GET /v1/models`) dan
  `GeminiProvider` (`GET /v1beta/models?key=`) kini mengimplement
  `ModelDiscovery`, bersama 8 provider native yang sudah punya `listModels()`
  (deepseek, fireworks, minimax, mistral, nous_portal, novita, openrouter,
  huggingface) — API key yang dimasukkan user kini otomatis menghasilkan
  daftar model yang bisa dipilih di GUI/CLI untuk semua keluarga adapter.
- `ChatRequest.toolChoice` kini dihormati adapter native: Anthropic
  (`tool_choice` auto/any/tool), Gemini (`tool_config`
  `function_calling_config` mode AUTO/NONE/ANY + `allowed_function_names`),
  dan Bedrock Converse (`toolConfig.toolChoice` auto/any/tool) — paritas
  dengan openai_compat/responses.
- SDK publik: `TikoProviders.models(id)` (`GET /v1/providers/<id>/models`)
  dan `TikoProviders.setSession(body)` (`POST /v1/providers/session`).
- Sumber embedding memori fleksibel: `memory.embed.provider: chat` memakai
  `embed()` provider chat terkonfigurasi (mis. Gemini / OpenAI-compat
  `/v1/embeddings`) sebagai fallback saat Ollama tidak tersedia; fail-closed
  (`StateError` jelas) saat provider chat tidak mendukung embedding.
- Routing vision: turn dengan attachment gambar kini diarahkan ke provider
  ber-capability vision (`Router.route(..., needsVision:)`, fail-open ke
  provider normal bila tidak ada); capability per-provider dapat dipaksa via
  config baru `providers.<id>.tool_calling` dan `providers.<id>.vision`
  (null = auto).
- Bedrock Converse streaming: decoder AWS eventstream biner (CRC-32
  diverifikasi per frame) + `_chatStream` di `BedrockProvider` — delta teks,
  tool call (fragmen JSON `toolUse.input` diakumulasi), usage, dan stop
  reason kini mengalir seperti transport lain; capability streaming kini
  `true` (sebelumnya "intentionally unsupported").
- Tool `tts_speak` (runtime): sintesis teks → file `.mp3` di
  `<workspace>/voice/` via provider TTS terkonfigurasi; fail-closed (hanya
  terdaftar saat `voice.tts_provider` di-set), sanitasi filename
  anti-traversal, cap 20 MiB.
- Endpoint voice: `GET /v1/voice/tts/providers` (katalog + penanda aktif)
  dan `POST /v1/voice/tts` (`audio_base64`) — 501 saat voice off.
- MCP marketplace: endpoint `GET /v1/mcp/registry/search` dan
  `POST /v1/mcp/registry/preview` (payload preview kini memuat `entry`
  terstruktur), halaman GUI **MCP marketplace** (cari → preview → pasang
  via `POST /v1/mcp/config` yang diaudit), dan SDK `TikoMcp`.
- Papan Swarm GUI: halaman read-only render `GET /v1/swarm/snapshot`
  (snapshot persist lintas proses) — status run/node, error, output tail.
- SDK: `TikoStream` kini multi-listener (broadcast + replay 1000 event
  terakhir per listener), resource baru `TikoVoice`, `TikoMcp`, dan
  `TikoTeams.swarmSnapshot()`.
- Persistensi pin provider/model per-sesi: override `/model` kini bertahan
  lintas restart daemon via `<dataDir>/session_models.json`.
- Validasi `bot.model` fail-closed: `bot_manage` menolak nilai yang bukan id
  provider terkonfigurasi (pesan error mengarah ke `GET /v1/providers`).

### Changed

- `ChatRequest.stream` kini dihormati `AnthropicProvider` dan `GeminiProvider`
  (dulu selalu non-stream meski capability mengklaim streaming); tes vision
  disesuaikan ke `stream: false` untuk kasus wire-format.
- Pinning model per-sesi kini diterapkan untuk semua adapter yang mendukung
  `withModel()` (tambah Anthropic dan Gemini; sebelumnya hanya
  OpenAI-compat dan Ollama native), dan `ProviderFactory` meneruskan
  `base_url` config ke `GeminiProvider` direct.
- Discovery Anthropic kini mengikuti pagination (`has_more`/`next_page`,
  hingga 20 halaman); discovery Gemini menyaring entri non-`generateContent`
  (fail-open bila `supportedGenerationMethods` absen); hasil discovery
  gagal/kosong tidak lagi ter-cache 15 menit (negative cache dihapus).
- `_capabilities()` factory kini jujur: `toolCalling: false` untuk llamacpp
  kecuali dipaksa via config `providers.<id>.tool_calling`.
- GUI: bottom-sheet pilih model kini memakai `ListView.builder`
  (virtualized) — aman untuk daftar model panjang.

### Added

- SDK publik (`packages/tiko_sdk`): klien HTTP + WebSocket murni Dart,
  **tanpa dependensi pihak ketiga** — fasad lengkap REST API agentd
  (`system`, `sessions`, `messages`, `chat` kompatibel OpenAI, `memories`,
  `skills`, `approvals`, `plans`, `teams`, `mission`, `logs`, `surfaces`,
  `providers`, `bots`) + `connectStream()` dengan tiket WS satu-pakai
  otomatis. Fail-closed (`ApiException`), retry aman hanya untuk metode
  idempoten/berkunci `Idempotency-Key` pada 429/5xx, batas `maxOutputBytes`.
  Dirancang bebas konflik lintas bahasa: interop Rust/Python/Go/Node cukup
  HTTP/JSON yang sama (panduan + contoh di docs/42, spesifikasi OpenAPI 3.1
  di `docs/sdk/openapi.yaml` untuk codegen seperti typify/openapi-generator).
- Rilis multi-platform (release workflow): binary `tiko`/`agentd`/`simpul`
  kini dibangun untuk **linux-x64**, **macOS arm64** (`*-darwin-arm64`, nama
  sesuai `scripts/install.sh`), dan **Windows x64** (`*-windows-x64.exe`),
  semuanya melewati attestation SLSA + SHA256SUMS di job `publish`;
  installer shell tetap linux/macOS (Windows belum didukung installer).
- L10n GUI (apps/agent_flutter 0.2.0): label Studio UI/density/approval
  (`UiuxLabels`) dimigrasi penuh ke ARB id/en (key `uiux*`) — satu jalur
  lokalisasi, lanjutan docs/34 P0.1.
- Paritas Codex lanjutan (docs/40): **(C1)** `tiko run <prompt>
  --output-schema <file>` — jawaban akhir wajib JSON valid sesuai JSON
  Schema subset (validator baru `schema_lite`: type/required/properties/
  items/enum/min/max) dengan fail-closed exit 3 bila tidak valid; **(C2)**
  `tiko review [--base BRANCH] [--staged]` — agent mereview diff git
  (cap 80k char) dengan temuan ber-severity + verdict
  `approve|request_changes` (exit 1 bila request_changes); **(C7)** preset
  config ala Codex profile — section `presets.<nama>` (`provider`,
  `security_profile`) + flag global `--use-preset NAMA`; **(C4)** MCP lazy
  start — `mcp.lazy_start: true` men-start server MCP saat interaksi
  pertama (turn-granularity, best-effort) alih-alih saat boot; **(C2)**
  sandbox network proxy — `sandbox.network_proxy` (URL atau `env:REF`)
  untuk backend docker (`--network bridge` + env key-only
  HTTP_PROXY/HTTPS_PROXY/NO_PROXY; bubblewrap tetap tanpa jaringan).
- Paritas OpenCode (docs/39): **(G1)** LSP client + diagnostics loop —
  config operator `lsp:` (argv tanpa shell), tool `lsp`
  (diagnostics/hover/servers) fail-closed, hook pasca-edit otomatis
  melaporkan diagnostics setelah `write_file`/`patch_file`; **(G2)**
  formatter engine — rule argv per ekstensi dengan placeholder `{file}`
  (config `formatter:`), auto-jalan setelah edit sukses (fail-open);
  **(G3)** todo tool per-sesi ala OpenCode — `todo_write`/`todo_read`
  (write-replaces, maks 64 item, status pending|in_progress|completed|
  cancelled); **(G4)** discovery UDP opt-in — `api.discovery: true` +
  `api.discovery_port` di agentd, CLI `tiko discover [--port N]`, dan
  installer binary `scripts/install.sh` (unduh release + verifikasi
  SHA256SUMS).
- Paritas Hermes lanjutan (docs/38): **(G1)** kompatibilitas penuh format
  skill standar agentskills.io — `SkillParser` kini memparse frontmatter
  dengan YAML sungguhan (block list, deskripsi ber-`:`, map `metadata`;
  fallback parser baris untuk frontmatter lama), kunci standar
  `allowed-tools` dan `metadata.triggers` dipetakan ke tools/triggers Tiko,
  serta `tiko skills export <slug> [--out <dir>]` menulis `SKILL.md` standar
  via `AgentSkillConverter`; **(G2)** bundling Nous Portal ala
  `hermes setup --portal` — config `nous_portal:` (`enabled`, `base_url`,
  `client_id`, SecretRef `api_key`, endpoint device/token opsional, scopes)
  dengan satu alur kredensial (SecretRef → token `tiko portal login`
  device-code RFC 8628 di `<dataDir>/portal.token` 0600) yang otomatis
  mengaktifkan backend pencarian `nous_portal` pada `WebSearchTool` dan
  browser cloud portal, plus perintah `tiko portal login|status|logout` dan
  callback `onAuthorizationRequired` pada `McpOAuthDeviceCode`.
- Paritas Codex (docs/37): **(F1)** lifecycle hook deny/rewrite ala Claude
  Code — kontrak stdout JSON pada tool hook fase `pre`
  (`{"decision":"deny","reason":...}` menolak dengan alasan,
  `{"decision":"allow"}` mengizinkan eksplisit; legacy exit 2 tetap jalan),
  gate lifecycle sinkron `HookExecutor.runGate` untuk event
  `user_prompt_submit` (tiap turn user; blocked → prompt ditolak dengan
  alasan + event `user_prompt.blocked`) dan `session_start` (turn pertama
  sesi), konteks tambahan (`additionalContext` / stdout plain) digabung ke
  blok `[HOOK PROMPT]` turn yang sama, plus event `context.pre_compact`
  sebelum kompaksi manual; **(F3)** manifest environment opsional
  `tiko.env.yaml` di workspace (binaries/env/files) divalidasi `tiko doctor`
  (check `env_manifest`, fail-open); **(F4)** plugin bundle
  `.tiko/plugins/<nama>/.tiko-plugin.yaml` (skill + hook + referensi MCP,
  validasi kontrak sama dengan config, fail-open per bundle, MCP digabung
  dedup by id); **(F5)** `forkSession` — fork/duplicate sesi opsional
  membuat worktree git tertaut (`agent.session_fork_worktree`, default
  OFF) dengan pemetaan durabel `session_worktrees.json` + event
  `session.forked`.
- Paritas Claude Code (docs/26 §7): **(P1)** handler hook baru `prompt`
  (teks di-inject sebagai blok `[HOOK PROMPT]` ke konteks turn berikutnya
  sesi pemicu, antrian per sesi maks 10) dan `mcp_tool` (panggil tool
  registry via `HookExecutor.toolRunner`, args statis; tanpa runner
  tercatat sebagai error hook — fail-closed observability); **(P2)** plan
  gate interaktif: tool `plan_submit`/`plan_status`/`plan_execute` + store
  persist `<dataDir>/plans/` — approve/reject HANYA via permukaan user
  (HTTP API baru `GET /v1/plans` dan `POST /v1/plans/{id}/approve|reject`),
  agent tidak bisa menyetujui rencananya sendiri; **(P3)** metadata skill
  ala Claude Code: frontmatter `context: fork` (tanda skill untuk konteks
  terisolasi), `preload:` (rantai skill ikut dimuat di `spawn_subagent`
  arg `skills`), `disable_model_invocation: true` (skill hanya dipicu
  user, di-skip auto-invoke); **(P4)** pesan lintas sesi dua arah: tool
  `send_session_message` + bus persist JSONL per sesi target, inbox
  di-drain per turn sebagai blok `[PESAN ANTAR-SESI]` (anti-loop,
  clamp 2000 char, antrian maks 20 drop-oldest, drain atomik); **(P6)**
  tool `workflow_run` — DAG langkah dieksekusi subagent terisolasi per
  level topologis (paralel), validasi ketat (nama unik, dependensi eksis,
  deteksi siklus Kahn), langkah ber-dependensi gagal di-skip, opsional
  `cross_check` verifikator per langkah, plus GitHub Action
  `.github/workflows/tiko-agent.yml` (workflow_dispatch + issue berlabel
  `tiko-agent` → agent headless via `tiko batch run`, hasil jadi komentar
  issue; skip jelas tanpa secret `TIKO_AGENT_API_KEY`).
- Dekomposisi lanjutan `main.dart` (2.314 → **168 baris**): state utama
  aplikasi `_AgentAppState` (shell, polling, aksi admin, dispatch route)
  dipindah ke `lib/app_state.dart` sebagai part library — pola part yang
  sama dengan `tiko_runtime`; entry point kini hanya `main()` + widget
  `AgentApp`. Skeleton loading bersama `StatusViews.skeletonList` kini
  dipakai di 6 titik loading halaman (logs list+detail, surfaces detail,
  agent config) menggantikan spinner `Center` — kontur tata letak terlihat
  sebelum data siap, konsisten dengan logs/tasks/shell yang sudah skeleton.
- Aksesibilitas & polish GUI menyeluruh: Semantics `header` pada judul kartu
  (dashboard via `InfoCard`, bot, hook, plugin, provider, channel, job
  otomasi, run misi, section channel/plugin/provider) — screen reader kini
  bisa melompat antar-section di halaman-halaman utama; transisi antarhalaman
  Material 3 (`FadeForwardsPageTransitionsBuilder` di semua platform, bagian
  tema resmi `TikoTheme`); golden test GUI diperluas dari 4 ke 10 baseline —
  setiap layar inti (DesktopShell, Approvals, Sessions, More, Teams) kini
  dirender pada tema gelap **dan** terang sehingga regresi kontras light
  mode terdeteksi CI; test aksesibilitas `card_header_semantics_test.dart`
  diperluas (judul `InfoCard` ikut diverifikasi header).

## [0.3.0] - 2026-12-08

Rilis pertama yang ditagih sejak backfill: `apps/tiko` 0.2.0 → **0.3.0** (CLI)
dan `apps/agent_flutter` 0.1.0 → **0.2.0** (GUI). Seluruh isi di bawah ini
sebelumnya terakumulasi di bagian `Unreleased` sejak backfill 2026-12-05.

### Added

- **Micro-interaction chat**: indikator mengetik tiga titik berdenyut pada
  placeholder jawaban asisten (reduce motion → titik statis), animasi masuk
  fade+slide 160 ms untuk pesan baru di daftar chat, dan transisi halus
  spinner↔ikon kirim di composer — semuanya hormat `disableAnimations`.
- **Bundle label terpusat `tiko_widgets`** (`TikoWidgetLabels` +
  `TikoWidgetLabelsScope`): semua string user-visible di pustaka (tooltip
  kirim, salin kode, pesan error genui/a2ui, label media, validasi form)
  jadi overridable oleh host — infra l10n package tanpa ARB terpisah;
  default Indonesia tetap. Scope di-wiring di builder `AgentApp`.
- CLI **`tiko eval mcp <corpus.json> [--server ID]`** (docs/35 §4, M2):
  korpus eval MCP terprogram di atas klien MCP produksi yang sudah dimuat
  `McpToolLoader` (akses via `clientById` baru; oauth, fallback legacy, dan
  allowlist pakai jalur loader yang sama). Output laporan JSON
  (`McpEvalSummary`), exit 1 bila ada kasus gagal — gerbang regresi.
  Test: `eval_mcp_cli_test.dart` (5).
- **Golden test layar inti GUI** (`apps/agent_flutter/test/golden_screens_test.dart`):
  4 baseline PNG (DesktopShell, Approvals, Sessions, More) dirender dengan tema
  asli TikoTheme pada viewport 1400×900 @ dpr 1.0 — anti-regresi tema dan tata
  letak; regenerasi via `flutter test --update-goldens`.
- Penutupan sisa gap kompatibilitas MCP (docs/36 §5 kini kosong):
  **CIMD** (Client ID Metadata Documents, draft-ietf-oauth-client-id-
  metadata-document) — `client_id` grant `authorization_code` boleh berupa
  URL HTTPS ≤2048; dokumen metadata di-fetch sekali dan divalidasi
  fail-closed (HTTP 200, ≤128 KiB, `client_id` cocok, `redirect_uris`
  memuat loopback; `token_endpoint_auth_method` dokumen menentukan metode
  auth efektif bila `auto`), dan **step-up authorization** RFC 9728 §7.5 —
  403 `insufficient_scope` memicu penggabungan scope (maks 32) di semua
  sumber token (client_credentials/authorization_code/device_code) lalu
  replay sekali dengan guard anti-loop. Test: `mcp_oauth_cimd_test.dart`
  (8), `mcp_oauth_stepup_test.dart` (8), plus paritas config
  (`tiko_config_test.dart`, `mcp_config_manager_test.dart`).
- Kompatibilitas MCP eksternal penuh (docs/03, docs/36): grant OAuth
  **device_code** RFC 8628 (`McpOAuthDeviceCode`, config `oauth.grant_type:
  device_code` + `device_auth_url`; poll sesuai spec, `slow_down` +5 detik,
  `expired_token`/`access_denied` gagal permanen), **fallback transport
  legacy HTTP+SSE** spec 2024-11-05 (`McpLegacySseRequired` +
  `LegacySseMcpClient`, fallback otomatis di `McpToolLoader` saat POST
  `initialize` ditolak 404/405, status `transport: legacy-sse`, endpoint
  POST wajib same-origin), dan **kapabilitas prompts/resources sebagai tool
  agent** (`McpPromptsListTool`/`McpPromptGetTool`/`McpResourcesListTool`/
  `McpResourceReadTool`; registrasi digate flag `expose_prompts`/
  `expose_resources` + allowlist nama derived + probe kapabilitas; parser
  bersama `McpCapabilityParser` untuk stdio dan Streamable HTTP). Test:
  `mcp_oauth_device_test.dart` (9), `mcp_legacy_sse_test.dart` (5),
  `mcp_extras_tools_test.dart` (10).
- Durable turn journal (docs/35 §1, A1): `TurnJournal` append-only JSONL
  bebas-konten (`dataDir/journal/turn_journal.jsonl`, pasangan `begin`/`end`
  per tool-call, rotasi 1 MiB atomik, fail-closed terhadap file korup),
  decorator `JournaledToolExecutor` paling dalam di chain executor, tool
  `turn_journal` (aksi `list`/`resume`) untuk self-recovery pasca-crash,
  default on (`agent.turn_journal != false`), status di
  `agentMonitorStatus()`. Test: `turn_journal_test.dart` (8).
- Reranker hybrid `tool_search` (docs/35 §2, T1): fusi RRF (k=60) peringkat
  leksikal + kosinus embedding deskripsi tool (embedder runtime dari
  `factory.buildEmbedder`, provider `memory.embed`); fail-closed ke leksikal
  murni bila embedder null/gagal/kosong; cache vektor cap 2048. Test:
  `tool_search_hybrid_test.dart` (6).
- Capability MCP tambahan (docs/35 §3): server `completion/complete`
  (kandidat enum inputSchema tool/prompt, prefix case-insensitive, cap 100 +
  `hasMore` + `total`) + `logging/setLevel` (`agent.logLevel`); client sampling
  SEP-1577 — `StdioMcpClient(onSampling: ...)` mendeklarasikan capability
  `sampling.tools` dan menjawab `sampling/createMessage` (null handler
  → -32601, callback throw → -32602), `HttpMcpClient(supportsSampling: true)`,
  validasi payload `tools`/`toolChoice` (`SamplingToolsValidation`). Test:
  `mcp_completion_sampling_test.dart` (5).
- Harness eval MCP deterministik (docs/35 §4, M2): `McpEvalHarness` +
  `McpEvalCase` (verifikasi programatik path dot JSON, akhiran `~` contains,
  `output`/`output~` teks mentah; JSON invalid = gagal jujur; never-raises) +
  `loadCorpus`/`parseCorpus`; runner-agnostic via kontrak `McpToolServer`
  (stdio + Streamable HTTP), pola MCPMark/MCP-Universe tanpa LLM-as-judge.
  Test: `mcp_eval_harness_test.dart` (14).
- Kompatibilitas MCP eksternal penuh (docs/36): grant OAuth
  `authorization_code` (login browser + PKCE S256 + discovery RFC 9728→8414
  + DCR RFC 7591 + resource indicator RFC 8707 + refresh token + token
  store 0600) kini dapat dikonfigurasi dari YAML `mcp.servers[].oauth`
  (`grant_type`, `server_url`, `authorization_url`, `registration_url`,
  `redirect_port`, `auth_method`, `use_discovery`, `use_pkce`) dan GUI
  `mcp_config_manager` — membuka Gmail/Google Workspace resmi (tanpa DCR,
  client_id/secret statis), Notion, Slack, dan server MCP ber-OAuth lain.
  Panduan koneksi per server populer + matriks kompatibilitas: docs/36.
  Test: `tiko_config_test.dart` (4 baru), `mcp_config_manager_test.dart`
  (2 baru), `mcp_and_search_test.dart` (2 baru).
- Triase wiring tool parity Hermes: 12 kelas tool yang sebelumnya hanya ada
  kelas+test tanpa registrasi kini ter-wiring di runtime via
  `createExternalParityTools` (gating env/platform teruji deterministik):
  `camoufox_browser`, `lightpanda_browser`, `nous_portal_browser`,
  `firecrawl_anydoc`, `file_browser`, `session_lens`, `traceverse_otel`,
  `alibaba_observability`, `hermes_cloud` (fail-closed tanpa env/binary),
  `termux` (hanya host Android), serta `langfuse` + `hermes_telemetry`
  (hanya bila env kredensialnya ada: `TIKO_LANGFUSE_API_KEY`+
  `TIKO_LANGFUSE_PROJECT_ID`, `TIKO_HERMES_TELEMETRY_KEY`).
- Telemetri efektivitas lazy tool-schema (R5) di `GET /v1/status`
  (`agent_monitor.tool_schema`): jumlah tool terdaftar, threshold/K subset,
  jumlah turn ber-tool, berapa yang memakai subset relevan, dan ukuran subset
  terakhir — read-only, bebas-konten, in-memory.
- Korpus eval seleksi tool BFCL-style (`ToolEvalCorpus.toolSelectionCases` di
  agent_core) untuk `notebook_edit`, `doc_create`, `pkg_lookup` — kasus
  `tool_precision`, `tool_irrelevance`, `tool_parallel`, `tool_multi_turn`,
  runner-agnostic via `EvalHarness`.
- Kontrak wiring tool (test `tool_wiring_contract_test.dart`): setiap kelas
  publik `implements Tool` di agent_tools wajib ter-bukti dikonstruksi di
  kode produksi (terdaftar, ter-wiring via factory, atau dihapus); allowlist
  kini kosong setelah triase 23 kelas yang tertunda (12 di-wiring, 10
  duplikat dihapus, 1 wrapper tak terpakai dihapus).
- Tiga tool baru di agent_tools (terdaftar di TikoRuntime): `notebook_edit`
  (edit struktural notebook Jupyter `.ipynb` nbformat 4 — read/insert/update/
  delete cell, tanpa eksekusi kernel; insert pada file baru membuat scaffold
  nbformat otomatis), `doc_create` (konversi markdown → html/docx/pdf pure-Dart
  tanpa dependensi baru: HTML dengan CSS inline, DOCX via ZIP+XML paket
  `archive`, PDF pola Helvetica single-stream; backup `.bak` otomatis), dan
  `pkg_lookup` (cek paket di registry pub.dev | npm | PyPI — versi terbaru/
  spesifik, deskripsi, lisensi, tautan; fail-closed 404, klien HTTP dapat
  disuntik untuk test). Test: `notebook_edit_test.dart` (7), `doc_create_test.dart`
  (8), `pkg_lookup_test.dart` (8).
- Fase 56 fase C–E (docs/33 §7): CLI `tiko config agent list|set <path>
  <value>` (snapshot whitelist + patch tervalidasi, paritas kontrak JSON
  CLI via `--json`; helper `parseAgentConfigValue`/`formatAgentConfigSnapshot`
  di tiko_cli), live-reload subset flag aman (`TikoRuntime.reloadAgentConfigFlags`
  + `agentConfigLiveSafePaths`: `agent.deliberation`, `adversarial_twin.*`,
  `task_classifier.*` — all-or-nothing, cache engine twin di-reset; respons
  PATCH `applied: live|pending_restart` dan snackbar GUI "langsung aktif"),
  dan monitor twin + deliberasi (`agent_monitor` di `GET /v1/status` dari
  `TikoRuntime.agentMonitorStatus()`, baris read-only tambahan di panel
  Settings). Test: `agent_config_reload_test.dart` (7), `tiko_cli_test.dart`
  (+7), `agent_config_view_test.dart` (6), `settings_test.dart` (+1).
- Pengaturan algoritma agent di GUI (fase 56 fase B): halaman "Algoritma
  agent" (route nav section Settings + pintasan dari panel Settings) yang
  merender snapshot whitelist `GET /v1/config/agent` per section — toggle
  bool, field angka, dropdown enum (`critic.mode`, `speaker_selection`), field
  teks/list — dengan bar simpan/buang draft; submit memanggil
  `PATCH /v1/config/agent` (all-or-nothing), snackbar sukses menampilkan
  revisi + kewajiban restart daemon, snackbar gagal menampilkan pesan
  validasi server. i18n EN=ID lengkap; test `agent_config_view_test.dart` (5).
- API settings algoritma agent fase 56 fase A: `GET /v1/config/agent`
  (snapshot whitelist bebas-secret: seluruh flag `agent.*` + section
  `adversarial_twin`, `deep_solve`, `task_classifier`, `graph_rag`,
  `group_chat`, `routine`, `prompt_evolution`, `critic`, `swe`, `voice`; nilai
  kunci API wajib referensi `env:VAR`, literal disamarkan) dan
  `PATCH /v1/config/agent` (body `{"updates": {path: nilai}}`; validasi tipe +
  rentang paritas parser config, all-or-nothing, satu commit atomik terevisi,
  berlaku setelah restart). RBAC: GET untuk viewer, PATCH hanya admin; server
  tanpa config file merespons 501. Implementasi `AgentConfigApi` (tiko_runtime)
  + `ConfigStore.replacePaths`; test `agent_config_api_test.dart` (15) dan
  `http_api_agent_config_test.dart` (6).

- Multi-profil M1–M2 (PR #322): registry `profiles.json` di
  `<TIKO_HOME|~/.tiko-agent>` dengan atomic write + fail-closed pada registry
  korup, validasi nama `^[a-z0-9][a-z0-9_-]{0,31}$`, dan CLI
  `tiko profile list|show|create|use|delete` (`--json` ikut kontrak JSON CLI).
  Flag `--profile NAME` diterima semua command (prioritas: `--profile` >
  `TIKO_PROFILE` > registry active > legacy); data config/workspace/secret
  terisolasi per home profil.
- Multi-profil M4 (PR GUI): toggle opt-in "Ingat token (terenkripsi)" di
  Settings — token daemon disimpan terenkripsi (SecretStore XChaCha20-Poly1305)
  di `<home-profil>/data/api.secrets`, passphrase hanya dari env
  `TIKO_SECRET_PASSPHRASE` (tanpa env → token tidak pernah disimpan,
  fail-closed); token tersimpan dipakai saat aplikasi dimulai bila tidak ada
  token daemon/dart-define; mematikan toggle menghapus secret.
- Multi-profil M3 (PR GUI): dropdown pemilih profil di panel Koneksi Settings
  (hanya tampil bila ada profil terdaftar), preferensi `ui.activeProfile`
  tersimpan lokal, dan desktop app me-bootstrap daemon pada home profil yang
  dipilih saat aplikasi dimulai ulang. i18n EN=ID lengkap.
- Infrastruktur tool & kredensial R1-R7 (docs/31): CLI
  `tiko credential list|show|rotate|revoke` (key selalu dimasked, ikut home
  profil), TTL + rotasi terjadwal pool kredensial
  (`agent.credential_max_age_days`, default 90, 0=off) yang di-enforce saat
  startup, stats kredensial di Security Center (GUI + `GET /v1/security`),
  tool `db_query` read-only via CLI host (psql/mysql/sqlite3 dengan guard
  `BEGIN READ ONLY` / `mode=ro` / whitelist statement / kredensial wajib
  `env:VAR`), tool `xlsx_read`/`xlsx_write` (OOXML tanpa dependensi baru),
  `calendar_ics_write` + `calendar_gcal` (REST v3, opt-in token env:VAR),
  eval BFCL-style di harness (`tool_irrelevance`, `tool_parallel`,
  `tool_multi_turn` + rate di summary), dan OAuth generik
  `oauth_connect`/`oauth_status` (authorization code + PKCE, loopback
  127.0.0.1, token disimpan ke credential store, konfigurasi YAML
  `oauth.connections`). R5 (lazy tool-schema) sudah ada sebelumnya
  (tool_search + tool_subset) - diverifikasi tanpa perubahan.
- Self-learning gaps G1–G5 (docs/32): pemicu otonom tool maker
  (`tool_maker.auto_enabled` default off — missed-tool/tool-error berulang
  memicu pipeline `make` dengan cooldown per signature + budget harian +
  event `tool_maker.auto_trigger|auto_result|auto_skipped`), evolusi prompt
  reflektif GEPA-style (`prompt_evolution.enabled` default off — siklus
  reflect → kandidat guideline → A/B interleaved pada tugas golden →
  promosi hanya bila weighted-rate naik > `min_improvement`, ledger persist
  `<data_dir>/prompt_evolution.json`, tool `prompt_evolve`, guideline aktif
  disuntik ke system prompt sebagai `[GUIDELINE EVOLUSI]`), harvest eval
  regresi dari kegagalan (`tiko eval harvest --failures` → JSONL
  `expect_success: false`, anti-timpa), distilasi skill antar-agent
  (`tiko skills distill <package.json> [--profile]` — `SkillPackage` →
  draft skill lokal via kondensasi heuristik/LLM + `SkillValidator`,
  selalu draft), dan cache lintas-instansi forged tools
  (`data/forged_tool_cache/manifest.json` ber-checksum sha256, atomic
  write, reinstalasi wajib lolos contract tests — fail-closed; event
  `tool_maker.cache_load` hanya bila ada instalasi/checksum error).
- Fase 51 — self-model S1–S3 (docs/33): interoception (`agent.interoception`
  default on — satu baris `[STATUS AGENT]` berisi iterasi maks turn, kredit
  harian terpakai/sisa, dan kegagalan tool berurutan disuntik ke system
  prompt tiap turn), kontrak subgoal (`agent.subgoal_contract` default on —
  kriteria penerimaan terstruktur di `/plan-execute` kini diverifikasi
  mesin: `file_ada:`/`output_cocok:`/`test_lulus:` fail-closed, kriteria
  gagal memicu retry sekali lalu langkah dilompati dan dilaporkan `✗ kriteria
  gagal`; kriteria bebas tetap diterima tanpa verifikasi mesin), dan
  self-model lintas domain (`agent.self_model` default on — pola
  gagal→perbaikan semua tool direkam ke memori prosedural bertag
  `self_model` dan ringkasannya disuntik sebagai blok `[MODEL DIRI]`;
  event `self_model.learned`; bertahan antar restart).
- Fase 52 — self-model S4–S7 (docs/33): retry ganti kelas strategi
  (`agent.retry_strategy` default on, kesempatan `retry_strategy_attempts`
  clamp 0..3 default 1 — saat loop terdeteksi, satu reprompt wajib
  mendeklarasikan axis perubahan via `[RETRY STRATEGI]`; retry tool+args
  identik ditolak deterministik sebelum eksekusi; mengulang terus tetap
  diakhiri `loop_detected`), provenance-weighted trust
  (`agent.provenance_trust` default on — urutan trust docs/33 di
  `MemoryReranker` + penanda bukti eksekusi opsional + resolusi konflik
  dedupe fakta: provenance lebih tinggi menang, seri → terbaru; kebijakan
  derajat sumber `[KEBIJAKAN SUMBER]` untuk langkah berisiko tinggi), hint
  kontrafaktual (`agent.counterfactual_hints` default on — dari entri error
  memory berpasangan cause+fix, satu kalimat "Sebelum melakukan X, cek dulu:
  Y" berkondisi via jalur error recall), dan handoff note terstruktur
  (`agent.handoff_note` default on — tool `handoff_note` 4 field wajib
  STATE/TRIED/DOUBT/NEXT dengan cap per field, disimpan per sesi dan
  di-inject di awal sesi lanjutan sebagai `[HANDOFF SESI SEBELUMNYA]`).
- Fase 53 — self-model S8–S12 (docs/33): value-density memory eviction
  (`agent.value_density` default on — usefulness Laplace dari telemetri
  proksi surfaced→turn sukses/gagal, eviksi bertahap cap 8/pass tiap 50
  turn, entri krusial diganti pointer `[POINTER]` bukan dihapus),
  rekonsiliasi kontradiksi (`agent.contradiction_reconcile` default on —
  konflik fakta owner-sama/similarity-tinggi/isi-beda diselesaikan
  deterministik via provenance trust; pihak kalah ditandai `pending`,
  tidak pernah dihapus), kalibrasi domain (`agent.domain_calibration`
  default on — keandalan Laplace per tool; domain buruk → blok prompt
  "WAJIB verifikasi"), VOI advisory (`agent.voi_gate` default on —
  langkah eksplorasi tanpa deklarasi keputusan dihitung dan dilaporkan
  sebagai advisory-telemetry), dan adversarial twin (tool
  `adversarial_twin` opt-in, `adversarial_twin.enabled` default **false**
  — LLM kedua menyerang draft berisiko tinggi; divergence + echo flag;
  budget cap harian; event bebas-konten; fail-closed).
- Fase 54 — keterikatan gate nyata self-model S10/S11 (docs/33):
  `DomainCalibrationGate` (`agent.domain_calibration_gate` default on —
  tool di domain dengan keandalan terukur buruk dieskalasi
  `allowed` → `needsConfirm`; verifikasi user wajib; hanya mengetatkan,
  anti-deadlock via re-check per call.id; event
  `calibration.gate_escalated` bebas-konten) dan `VoiEnforceGate`
  (`agent.voi_gate_enforce` default **off** — setelah 6 langkah eksplorasi
  beruntun tanpa deklarasi VOI, panggilan eksplorasi berikutnya tanpa
  deklarasi ditolak fail-closed dengan instruksi pemulihan; counter reset
  setelah blok/deklarasi; per-sesi; event `voi.blocked` bebas-konten).
- Fase 55 — deliberasi berbudget + voice wiring + MCP client Tasks/Prompts
  + S12 auto-verdict + koreksi docs:
  (1) `DeliberationPolicy.decide` (docs/33 #4, deterministik tanpa LLM):
  mode task + tekanan kredit harian (`agent.deliberation` default on,
  fail-closed netral tanpa limit) → reasoning-effort turn — mode deep-ish
  naik ke `high` saat tekanan < 0.70 dan tanpa effort eksplisit, refleks
  wajib + effort clamp `low` saat ≥ 0.90, upgrade ditahan di 0.70–0.89;
  event `deliberation.policy` bebas-konten; override manual `/effort` tetap
  menang.
  (2) Voice wiring (docs/23 §5b.6): katalog `TtsProviderFactory` kini
  ter-wire ke config section `voice:` (`tts_provider` default kosong = off;
  kunci API hanya env `env:VAR`), `VoiceBinding.resolve` fail-closed
  (unknown id tanpa `command_template` → null), getter
  `TikoRuntime.voiceProvider`.
  (3) MCP client Tasks & Prompts sisi client (docs/03): `StdioMcpClient`
  kini punya `listPrompts()` (cap 32), `getPrompt()` (validasi role +
  konten), `callToolAsTask()` (allowlist tetap wajib; taskId diparse dari
  `task.taskId`/`taskId`/structuredContent), dan `getTask()` — fail-closed,
  fixture mock server diperluas aditif.
  (4) S12 auto-verdict advisory (opt-in ganda): config
  `adversarial_twin.auto_on_high_risk` default **off** — bila aktif, output
  turn ber-tool risk high/critical diserang twin otomatis → event
  `twin.auto_verdict` bebas-konten; hasil turn tidak pernah diubah.
  (5) Koreksi docs/18: metadata vector path `dense_used` terkonfirmasi
  sudah ada sejak P1.1 (`SelfRagAssessment.toJson` → event
  `rag.evidence_gate`) — catatan PR #332 yang keliru diperbaiki.

### Fixed

- Bug factory TTS: id katalog `deepinfra` ada di `TtsProviderCatalog` tetapi
  `TtsProviderFactory` melempar — kini dipetakan ke `OpenAiTtsProvider`
  (baseUrl `https://api.deepinfra.com/v1/openai`, model `hexant/inflect-2`).
- Koreksi docs/03: klaim "resume/cursor GET SSE" dan "OAuth dynamic client
  registration belum didukung" sudah basi — GET SSE resume via
  `Last-Event-ID` dan engine authorization_code+PKCE+DCR sudah ada di
  kode; bagian Auth HTTP ditulis ulang merujuk docs/36.
- Audit wiring menyeluruh menemukan 4 file mati (nol referensi produksi dan
  test) dan menghapusnya: `agent_tools/src/web_search_tool.dart` (duplikat tua
  `WebSearchTool` — jalur wired adalah `web_search.dart` 9-provider via
  `builtin.dart`), `agent_tools/src/audio_tools.dart` (duplikat TTS/STT —
  jalur wired `agent_gateway/tts.dart`+`stt.dart`),
  `agent_tools/src/checkpoint_manager.dart` (duplikat — jalur wired
  `agent_core/checkpoints.dart`), dan `agent_core/src/progressive_skill_loader.dart`
  (tidak pernah diekspor/diimpor/test). Kontrak wiring
  (`tool_wiring_contract_test.dart`) diperkuat: bukti instantiasi kini
  import-aware (graph import/export/part transitif + conditional export),
  kelas nama-duplikat diverifikasi per file definisi, deklarasi konstruktor
  primer tidak lagi dihitung sebagai pemakaian, dan komentar satu-baris
  penuh dihapus sebelum pemindaian — menutup blind spot yang membuat
  duplikat mati lolos allowlist kosong. docs/23 dikoreksi (klaim
  `audio_tools.dart` terwiring).

### Removed

- Sepuluh kelas tool duplikat/superseded dihapus dari agent_tools (fungsinya
  sudah tercakup tool terdaftar; akses MCP layanan lewat konfigurasi server
  MCP generik `mcp.servers`): `BrowserbaseTool` + `BrowserUseTool`
  (digantikan backend `cloud_browser`), `BrowserCdpTool` +
  `BrowserDialogTool` + `BrowserVaultTool` (digantikan `browser` via
  `cdp_browser.dart`), `FirecrawlBrowserTool` (digantikan `firecrawl_anydoc`
  + firecrawl di `web_search`), `GitHubMcpTool` + `DeepWikiMcpTool` +
  `LinearMcpTool` (digantikan MCP generik), dan `CheckpointToolWrapper`
  (runtime memakai jalur `rollback`/`patch_file`/`list_checkpoints`).

## Backfill riwayat (2026-11-26 – 2026-12-05)

Bagian ini direkonstruksi dari judul PR yang sudah merge (sumber: GitHub);
satu baris per PR, dikelompokkan per periode. Sebelum CHANGELOG ini ada,
aturan entri per PR belum berlaku.

### 2026-11-26 – 2026-11-28 — paritas Hermes Agent & fondasi GUI (#199–#234)

- #199 — navigasi GUI baru + output JSON CLI yang konsisten.
- #200–#220 — paritas Hermes fase 1–35: ketahanan runtime (guard empty-response,
  repetisi, rate-limit, ESTOP, liveness turn, preflight), observability (usage
  pricing, credits, compaction event), checkpoint + `/undo` + `/context`,
  `/btw`, `/fast`, `/plan`, `/insights`, file-safety guard, idle compaction,
  RAG-01 rehidrasi + Self-RAG gate, ToT/LATS `deep_solve`, task classifier +
  router, API-Bank schema, RAPTOR-lite/GraphRAG-lite, inter-agent messaging
  group chat.
- #221 — paging control-flow ala MemGPT (`ContextPager` + tool `memory_page`).
- #222 — pipeline LATM maker/user tool-generation.
- #223–#225 — adopsi bot ala Grok Bot: routines, smart approvals, review
  learnings, team bot sharing, X/Twitter gateway, meeting notes, check-in
  proaktif, skill packages, CRITIC gate, curriculum, SOP templates, SWE pipeline.
- #226–#228 — perbaikan menyeluruh hasil audit (hygiene git, CI, SDK, guard
  turn) + polish GUI chat (usage token, timestamp, ekspor header, regenerate).
- #229–#231 — draft persisten, carousel varian jawaban, i18n penuh GUI (EN+ID).
- #232–#234 — tool prediksi callable dari chat + 7 tool baru riset eksternal +
  perbaikan LLM-usability.

### 2026-11-29 — riset pencarian, training lokal, benchmark (#235–#252)

- #235–#238 — perbaikan audit Awesome AI Agents (Fase A), critic evidence,
  real step output orchestrator, benchmark internal gabungan (SWE-bench subset
  + tool-use + RAG golden).
- #239–#243 — pipeline dataset training AI lokal fase T0–T5: consent ledger,
  DPO dari feedback, judge LLM panen, validator, provider llamacpp adapter,
  induksi workflow, endpoint `/v1/training*`, GUI Training, eval gate CI.
- #244–#251 — riset pencarian 12 domain (30 paper): web search keyless
  `ddg_html` + fallback chain, BM25F, HyDE, HippoRAG-lite, SPECTER-lite
  rerank, recency half-life, `docs_ingest`, `log_search`, call-edge graph.
- #252 — audit source-vs-docs: peta package/modul/algoritma + refresh docs stale.

### 2026-11-30 — otonomi mandiri V1–V5 (#253–#258)

- #253 — `bot_manage` (AI membuat bot baru) + `tool_maker` default on.
- #254 — `tiko update` self-update ber-ESTOP + unit systemd agentd.
- #255 — `tiko training cycle` orkestrasi pipeline training satu perintah.
- #256 — papan misi: mission scan deterministik + tool `mission_board`.
- #257 — loop self-dev: tool `self_dev` branch/gate/push/PR/CI fail-closed.
- #258 — ekonomi otonomi: router auto-downgrade ke model lokal saat kredit
  mendekati limit.

### 2026-12-01 — mission executor, native FFI, memori generasi baru (#259–#273)

- #259–#266 — F15–F21: binding job↔bot + budget bot, jadwal orkestra swarm
  (job↔team DAG), mission executor (klaim atomik → turn bounded), mission
  autopilot, governance, escalation & self-healing quarantine, mission board
  GUI+CLI, integrasi native FFI (BLAS/Argon2/llama.cpp) fail-closed.
- #267 — kompaksi delta gaya ACE (playbook bullet append-only anti
  context-collapse).
- #268–#269 — LlamaCppProvider v2 (worker isolate persisten) + memori
  bi-temporal ala Zep/Graphiti + harness LongMemEval-style.
- #270–#273 — self-evolution non-greedy DGM (arsip varian + rollback aktif),
  kurikulum otomatis frontier ala Voyager, memori graf entitas ala HippoRAG,
  Meta Agent Search ala ADAS.

### 2026-12-02 — hardening, interop, efisiensi token (#274–#288)

- #275–#277 — pengosongan daftar hutang (lint, coverage gate, release pipeline),
  temuan P1/P2/P3 audit (compactor, db_search, ssrf, prompt_guard, telegram,
  sqlite_store, agent_team, fts_index, installer).
- #278 — penutupan seluruh gap paritas Hermes (144/144).
- #279–#285 — harness GAIA-style + tau2-style, perbaikan T1–T7 pencarian +
  provider BrightData/Apify, 10 temuan UI/UX, agent-ux R1–R3 (undo turn,
  approval card terinformasi), paritas tool debugging Claude, efisiensi token
  R1–R6 (baseline tools, pagination MCP, knob compactor, nudge, recovery).
- #286–#288 — MCP hardening & spesifikasi (screening poisoning, anti rug-pull,
  structured output, lazy schema, elicitation, progress, prompts), SSE
  streaming McpHttpServer, interop audit eksternal (MCP Registry, A2A v1.0
  incoming, subagent latar, OTel GenAI), `nl_to_sql` opt-in, interop tahap 2
  (A2A message/stream + push notification).

### 2026-12-03 — wizard GUI, pencarian pesan, gateway (#289–#304)

- #290–#292 — moderator chat dua lapis + `svg_design`, A/B skill trial, digest
  harian + ringkasan moderasi.
- #293–#294 — webhook inbound universal `/webhooks/custom/{id}`.
- #295–#304 — deretan GUI: halaman Integrasi + syntax highlighting, pencarian
  dalam sesi & lintas sesi (`/v1/sessions/search`), wizard provider + API key,
  wizard server MCP + toggle tool, form kredensial channel + backup/export
  settings, hot-reload provider config tanpa restart, highlight istilah
  pencarian, shortcut Esc.

### 2026-12-04 — backup, conformance protokol, paritas 60 sumber (#305–#317)

- #305–#307 — paritas GUI menyeluruh (research, teams, estop, insights,
  compact), backup/restore data pengguna + auto-backup harian, restore
  selektif dari GUI.
- #308–#312 — rekomendasi audit R1–R5 (plan-execute, tool hooks CRUD, A2A,
  skill permissions, config migrations), conformance A2A v1.0 (`tasks/list`,
  `tasks/cancel`, `tasks/resubscribe`, header `A2A-Version`) di server
  standalone dan endpoint daemon `/v1/a2a`.
- #313–#317 — AST-lite chunking `code_search`, parity email IMAP read,
  paritas penuh gap 60 sumber (MCP stateless 2026-07-28, A2A card signing
  JWS, RBAC API keys, `tiko bench`, tool extended SigV4/doc_extract/mlx,
  durable plan `--resume`), MRTR input_required (SEP-2322), SEP-414 trace
  propagation, A2A binding HTTP+JSON, docs/26 interop R1–R5, optimasi
  menyeluruh (ACP client-side, codebench, OTel GenAI hirarki).

### 2026-12-05 — gap terakhir, UI/UX hardening, roadmap (#318–#320)

- #318 — A2A per-client auth, tau2 user simulator LLM, submission leaderboard
  HAL, CLI LongMemEval, audit bersih `scripts/`.
- #319 — hardening UI/UX: `Semantics(header:)`, setting skala teks,
  skeleton loading, render math markdown `$$..$$`, streaming TUI, PWA service
  worker.
- #320 — roadmap multi-profil & hygiene rilis (docs/30).
