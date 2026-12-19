# 03 — Tools, Sandbox, MCP dan Skills

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


> **Catatan status:** dokumen ini adalah panduan tools, MCP, sandbox, dan skills. Source dan test pada commit `73bbec5` adalah kontrak implementasi; status CI harus dibaca dari GitHub Actions.

**Snapshot:** `73bbec5` (20 November 2026).

## 1. Tool contract dan registry

Semua tool diregistrasi sebagai `ToolSpec` dan dijalankan melalui `RegistryToolExecutor`. Registry memvalidasi object arguments menggunakan subset JSON Schema (tipe, required, minLength, enum dan nested object) sebelum adapter dipanggil. Executor menerapkan timeout per tool dan memotong output di batas `maxOutputChars`.

### Tool inti yang didaftarkan runtime

| Kelompok | Nama/fitur | Keterangan |
|---|---|---|
| Built-in | `datetime`, `calc`, `list_dir`, `grep`, `probe`, `read_file`, `write_file`, `shell`, `web_fetch`, `web_search` | Dibuat oleh `createBuiltinTools`; kalkulator memakai `agent_calc` sandbox |
| Arsip | `unzip_archive` | Ekstrak zip di dalam workspace (Fase A.2); anti path-traversal, batas 500 entry / 16 MiB per-entry / 64 MiB total |
| Verifikasi | `verify_project` | Jalankan perintah build/test/analyze (Fase B); exit code + output tail; metachar dilarang, argv-exec tanpa shell bila tidak ada sandbox; gate objektif loop `tiko fix` |
| Coding agent | `code_context`, `git_status`, `git_diff`, `git_log`, `git_commit` | Repo map + find/refs simbol (Dart/Py/JS-TS, Go/Rust/Java/Kotlin) tanpa LSP, read-only; git toolset argv array tanpa interpreter shell dengan subcommand whitelist, pathspec tervalidasi PathSafety, jail workspace; `git_commit` risk medium (message 1-200 char, hanya staged/pathspec eksplisit, tanpa amend/force) (Fase F2, `docs/15` §3) |
| Orkestra tim | `bot_team`, `bot_manage` | Jalankan tim bot pada satu tujuan (Fase C): dekomposisi otomatis planner → DAG paralel → sintesis → review critic; opsional `team_id` tim tersimpan dan `verify_command` gate objektif; event progress maks 12 node. `bot_manage` (baru): CRUD profil bot dari model lewat BotStore yang sama dengan REST `/v1/bots` — id `[a-z0-9][a-z0-9_-]{0,63}`, `tool_allowlist` divalidasi terhadap registry (fail-closed, allowlist kosong = turn tool bot ditolak sesuai B1), risk high approval-gated; bind/unbind tetap via REST/CLI |
| HTTP | `http_request` | Domain allowlist dan SSRF guard sesuai implementasi adapter |
| Memory | `memory_search`, `memory_add` | Melalui `MemoryStore` runtime |
| File recovery | `patch_file`, `rollback`, `list_checkpoints` | Checkpoint workspace dan rollback |
| Browser | `cdp_browser` | Memerlukan endpoint/browser CDP yang tersedia; tidak otomatis terpasang pada host. Preset izin ala Antigravity `browser.permissions.{read_url,execute_url,download_url}` (semua default `true`, fail-closed bila dimatikan); `screenshot`/`pdf` tanpa path tersimpan otomatis sebagai artifact `.tiko/browser/`; aksi `record` merekam screencast CDP (`Page.startScreencast`) sebagai urutan frame PNG + manifest di `.tiko/browser/recording-<ts>/` |
| IDE/ACP | `ide_integration` | Opt-in via config `agent.ide_integration` (default false); daftar tool ACP dibaca live dari registry (termasuk tool MCP/script yang dimuat belakangan); server ACP bind loopback, bearer-token opsional |
| Scheduler | `schedule_job`, `list_jobs`, `cancel_job` | Menulis/membaca `JobStore` |
| Error/coordination | `error_lookup`, `error_record`, `lease` | Penyimpanan error dan lease |
| Invariant/evidence | `invariant_declare`, `invariant_check`, `claim`, `verify_claims` | Guard/inventory klaim dan bukti runtime |
| Deferred/decision/undo | `defer_question`, `answer_deferred`, `list_deferred`, `record_decision`, `why`, `impact_map`, `record_undoable`, `undo`, `list_undo` | Pelacakan keputusan, pertanyaan, dampak dan aksi undoable |
| Governance | `effect_preview`, `secret_broker` | Preview efek dan broker rahasia; tetap tunduk pada gate |
| Agent | `spawn_subagent`, `tool_forge`, `plan_task` | Subagent runtime (parallelSafe, budget/cancellation), tool forge dan perencanaan; beberapa ditambahkan di bootstrap daemon/runtime |
| Pencarian & pengetahuan | `code_search`, `code_semantic`, `tool_search`, `session_search`, `log_search`, `log_probe`, `db_search`, `nl_to_sql` | BM25-lite + chunking per-definisi (R6-lite); hybrid RRF semantic index (S22); BM25 spec tool + benchmark ToolRet-lite (R12) + fusi RRF leksikal+kosinus embedding deskripsi tool (embedder `memory.embed`, fail-closed ke leksikal murni, cache vektor cap 2048); pencarian sesi; BM25 atas log observability + filter waktu + clustering template (R13); tail/grep log read-only (F3); SQLite read-only ber-sandbox (R7); NL→SQL opt-in (`agent.nl_to_sql`): pertanyaan natural → SELECT/WITH read-only via LLM auxiliar, divalidasi `sql_guard`, eksekusi via `db_search` (R7-lanjutan) |
| RAG & memori lanjutan | `rag_ingest`, `rag_query`, `docs_ingest`, `memory_update`, `memory_forget`, `memory_page`, `layered_memory`, `hdc_memory`, `raptor`, `graph_query` | Pipeline hybrid + Self-RAG gate + HyDE opt-in (R8); ingest dokumen lokal (R9); BM25F + recency + HippoRAG-lite (R2/R3/R11); paging ala MemGPT (Fase 36); memory HDC; RAPTOR-lite (Fase 33); GraphRAG-lite via simpul_core (Fase 34) |
| Riset | `deep_research`, `schedule_research`, `schedule_digest` | Riset multi-putaran refine + verify claims + dedupe + export PDF (F4); job riset/digest terjadwal (docs/13) |
| Otonomi/self-learning | `routine`, `deep_solve`, `tool_maker`, `tool_package`, `curriculum`, `sop`, `swe_fix`, `critic`, `authz`, `review_learnings`, `meeting_notes`, `checkins`, `skill_benchmark`, `usage_report` | Rekam/replay rutin (Fase 38); ToT/LATS bounded (Fase 30); pipeline tool-generation LATM (Fase 37) + marketplace paket (Fase 45); kurikulum Voyager (Fase 47); SOP MetaGPT (Fase 48); pipeline SWE (Fase 49); CRITIC gate (Fase 46); smart approval ber-TTL (Fase 39); pelajaran bot wajib approve (Fase 40); notulen deterministik (Fase 43); proactive check-ins (Fase 44); benchmark multi-turn (EVAL-02); laporan biaya/token. `tool_maker` kini default on (setiap pemanggilan tetap wajib konfirmasi — risk high + never cache; contract tests fail-closed tanpa sandbox; matikan via `tool_maker.enabled: false`); tool lain sebagian opt-in via config — lihat docs/00-INDEX |
| Orkestra lanjutan | `group_chat`, `agent_team`, `bot_team` (di atas) | Group chat AutoGen-style (Fase 35, opt-in); run tim tersimpan satu panggilan |
| Smart home & perangkat | `smart_home`, `computer_use`, `termux` | Home Assistant/Tuya/eWeLink/Google SDM via env (F6.1, risk high approval-gated; real-time/automasi docs/131); desktop headless xdotool/scrot (F10, default off); Termux API (host mobile; hanya terdaftar di host Android, via `external_tool_wiring.dart`) |
| Browser & scraping parity Hermes | `camoufox_browser`, `lightpanda_browser`, `nous_portal_browser`, `firecrawl_anydoc`, `file_browser` | Lifecycle proses camoufox (env `TIKO_CAMOUFOX_PATH`, fail-closed tanpa binary); CDP lightpanda (env `TIKO_LIGHTPANDA_WS`); cloud browser Nous Portal (env `NOUS_PORTAL_API_KEY`, fail-closed); ekstraksi dokumen Firecrawl (env `FIRECRAWL_API_KEY`, fail-closed); browse file lokal (preview + depth). Ter-wiring via `external_tool_wiring.dart` (2026-12); kelas duplikat superseded (`browserbase`/`browseruse`/`browser_cdp`/`browser_dialog`/`browser_vault`/`firecrawl_browser`) dihapus — fungsinya tercakup `browser` + `cloud_browser` |
| Observability eksternal | `session_lens`, `traceverse_otel`, `alibaba_observability`, `hermes_cloud`, `langfuse` (gated), `hermes_telemetry` (gated) | Analisis trajectory JSONL; OTLP/HTTP JSON (default `127.0.0.1:4318`); Alibaba SLS Web Tracking (env `TIKO_ALIBABA_SLS_*`); Hermes Cloud deploy (env `TIKO_HERMES_CLOUD_URL`+`HERMES_CLOUD_TOKEN`, risk high); Langfuse hanya bila `TIKO_LANGFUSE_API_KEY`+`TIKO_LANGFUSE_PROJECT_ID` ada; Hermes Telemetry hanya bila `TIKO_HERMES_TELEMETRY_KEY` ada. Akses MCP layanan (GitHub/DeepWiki/Linear) lewat konfigurasi server MCP generik `mcp.servers`, bukan tool khusus |
| Eksekusi & media | `execute_code`, `speech_to_text`, `text_to_speech`, image/video generation (opt-in) | Polyglot 9 bahasa inti + registry 100 bahasa (F8.3/b); STT/TTS multi-provider; gambar/video via router provider bila diaktifkan config |
| Desain vektor | `svg_design` | Generator SVG pure-Dart deterministik (roadmap mandiri 2026-12): logo/poster/chart bar|garis/diagram alur dari spec terstruktur; 5 palet; teks di-escape XML; output `.svg` wajib di dalam workspace (path traversal ditolak); tanpa LLM untuk geometri |
| Prediksi pasar | `prediksi_*` (16 tools: teknikal, siklus, monte carlo, arima, lstm-lite, logreg, ensemble, regime, onchain, fear-greed, risiko, backtest, tuning, dll.) | Deterministik/eksak di atas paket `prediksi` (bukan LLM); lihat README paket |
| Produktivitas | `kanban`, `worktree`, `skills_hub`, skill share | Papan Kanban, git worktree, Skills Hub + berbagi skill (Fase B3) |
| Otonomi/self-learning (A/B) | `ab_skill_trial` | Uji A/B terpasang kandidat vs incumbent skill pada tugas golden yang sama (interleaved, deterministik, docs/15 §33); verdict promote/keep/inconclusive fail-closed; tool verdict-only (tanpa perubahan skill); gate opsional di loop perbaikan otomatis `SelfLearningEngine.abGate` |
| Otonomi (docs/15 §13-§14) | `mission_board`, `self_dev` | `mission_board` aksi `scan` (risk medium): sinyal kegagalan nyata → proposal misi ke backlog Kanban, dedupe idempoten. `self_dev` (risk high, approval-gated): loop self-dev GitHub — status/branch/commit, push **wajib lulus gerbang regresi eval replay** (fail-closed; `allow_ungated: true` eksplisit untuk melewati), PR draft, baca CI; git argv tetap tanpa shell, token env `GITHUB_TOKEN`/`GH_TOKEN` (tanpa token aksi remote ditolak) |
| Integrasi GitHub & feed (P0) | `github_read`, `github_comment`, `feed_check` | GitHub REST v3: `github_read` (read-only — list/detail issue, PR, komentar; token env `GITHUB_TOKEN`/`GH_TOKEN`, fail-closed tanpa token), `github_comment` (risk high approval-gated, POST komentar issue/PR, body maks 8000); `feed_check` (watcher RSS 2.0 + Atom — parser minimal pure-Dart, item baru sejak cek terakhir, state dedupe FIFO 200 id di workspace `.feed_state/`, fetch default http(s) + SSRF guard, risk low) |
| Ekstensi | Script tools dan MCP proxy tools | Hanya setelah konfigurasi/host memenuhi persyaratan sandbox dan allowlist |

Status nama tool yang aktif dapat berbeda sesuai host/config: script/MCP yang gagal memenuhi syarat tidak dipasang. MCP proxy memakai nama `mcp_<serverId>_<originalToolName>` sehingga nama server ikut menjadi namespace. `ToolRegistry.registerAll()` melakukan preflight seluruh batch; collision dengan registry atau duplikasi di dalam batch menolak seluruh registrasi tanpa menyisakan sebagian tool.

## 2. Urutan izin dan eksekusi

1. AgentLoop meminta PermissionGate memeriksa setiap tool call.
1b. Edit loop guard (F2, opt-in `agent.edit_loop_verify`, default false): setelah `patch_file` sukses, seluruh tool lain ditahan fail-closed sampai `verify_project` sukses; tool yang ditahan tidak dieksekusi dan dicatat di audit.
2. Permintaan yang memerlukan konfirmasi menunggu keputusan manusia dari channel yang memiliki approval UI. Channel tanpa mekanisme approval yang aman ditolak.
3. Bila disetujui, gate memvalidasi ulang capability token; token capability tidak diteruskan ke adapter maupun hasil tool.
4. Semua permission diperiksa berurutan sebelum eksekusi. Hanya panggilan berurutan dengan `ToolSpec.parallelSafe == true` dapat dijalankan bersamaan; tool tanpa opt-in adalah serial dan menjadi barrier.
5. Hasil tool dicatat ke audit dan disanitasi. Output workspace dan eksternal dibungkus sebagai data tidak tepercaya; session taint yang meminta konfirmasi tambahan hanya dipicu sumber eksternal (web, HTTP, browser, MCP, script), bukan setiap pembacaan file lokal.

## 3. Sandbox dan tool eksternal

`SandboxRunner.detect()` dapat menemukan `bubblewrap`, Docker, SSH atau `none`. Shell execution, script tools, MCP child processes dan tool forging memiliki kebijakan sandbox masing-masing. Script tools hanya dimuat bila tersedia sandbox OS yang dapat dipakai. MCP stdio baru dijalankan setelah daemon memiliki instance lock.

`none` bukan isolasi OS. `proot` pada Termux juga bukan batas keamanan kuat. Jangan mengiklankan eksekusi shell/MCP sebagai terisolasi kuat pada host tanpa sandbox OS.

Operator yang benar-benar memahami risikonya dapat mengaktifkan `sandbox.allow_host_exec` (default `false`): bila tidak ada sandbox OS, tool `shell` menjalankan argv array TANPA interpreter shell (metachar tak bisa dieksekusi), dengan validasi `PathSafety` + jail workspace + timeout + batas output yang sama dengan `verify_project`. Ini tidak menjadikan eksekusi terisolasi — jalankan sebagai user terbatas. (Fase F1, `docs/15` §2; uji: `shell_host_exec_test.dart`.)

`SsrfGuard` melakukan validasi DNS/IP dan koneksi terjaga untuk memblokir alamat loopback, privat, link-local dan reserved. Proteksi ini harus tetap digunakan oleh semua adapter HTTP yang menerima URL dari model/user.

## 4. MCP configuration

Tiko mendukung server MCP `stdio` dan `http`. Config membatasi maksimal 8 server, ID unik, allowlist nama tool non-kosong (maks 128), risk minimal `medium`, dan SecretRef environment/header. Secret mentah di YAML ditolak.

Contoh bentuk konfigurasi (ganti command/URL, tool dan secret sesuai server yang dipercaya):

```yaml
mcp:
  servers:
    - id: local_docs
      type: stdio
      command: python3
      args: [tools/mock_mcp_server/server.py]
      allow: [search_docs, read_doc]
      risk: medium
      enabled: true
      env:
        API_KEY: env:DOCS_MCP_KEY
    - id: remote_docs
      type: http
      url: https://mcp.example.invalid/mcp
      protocol_version: '2025-11-25'
      max_read_retries: 2
      allow: [search_docs]
      risk: high
      enabled: false
      headers:
        Authorization: env:DOCS_MCP_AUTH
```

Contoh di atas hanya skema ilustratif. Jangan aktifkan server yang belum diverifikasi sumber, hak akses, jaringan dan tool-nya. Endpoint `http` adalah URL jarak jauh yang dideklarasikan administrator; loader sengaja tidak menjalankan `SsrfGuard` pada endpoint ini. Karena itu hanya operator tepercaya yang boleh mengubah config MCP dan URL-nya harus ditinjau agar tidak menunjuk ke localhost/private metadata/internal network yang tidak diizinkan.

### Namespacing dan collision policy

Setiap proxy diberi nama `mcp_<serverId>_<originalToolName>`. Built-in tidak dapat ditimpa oleh MCP karena registry menolak nama yang sudah dipakai. Jika server mengembalikan nama tool duplikat setelah namespacing, atau tool bentrok dengan registry, seluruh server tersebut ditolak dan client ditutup. Batch registrasi bersifat atomic; tidak ada proxy parsial yang tersisa setelah kegagalan. Tidak ada silent overwrite atau kebijakan priority yang menyembunyikan tool lain.

### Stdio

`StdioMcpClient` melakukan negosiasi modern melalui `server/discover` (jalur spec `2026-07-28`) dan fallback ke `initialize` versi `2025-11-25` bila server legacy menolak/timeout. Parser juga menerima framing `Content-Length` untuk kompatibilitas server lama, selain JSONL. Server hanya boleh menerima tool yang ada pada allowlist.

### Streamable HTTP

`HttpMcpClient` menangani initialize/session ID, header `mcp-session-id` dan `mcp-protocol-version`, JSON tunggal/batch, SSE pada respons POST, serta GET SSE opsional untuk notifikasi server-to-client. Runtime config mendukung `protocol_version` per server HTTP (default `2025-11-25`, baseline); negosiasi selaras stdio: client mencoba versi modern `2026-07-28` lebih dulu, lalu jatuh ke baseline bila server menolak (RPC error/HTTP 4xx) atau menurunkan versi lewat hasil initialize; versi hasil negosiasi dipakai pada request berikutnya, GET, dan DELETE. Read-only JSON-RPC methods memiliki retry terbatas (default 2, atur melalui `max_read_retries` bernilai 0–3) untuk network exception atau status HTTP transient (408/425/429/502/503/504); `tools/call` dan notifications tidak diulang. Notifikasi GET tersedia melalui `serverEvents` dan `notifications`; server-initiated JSON-RPC request ber-ID di-dispatch ke `McpServerRequestHandler` (via `EnhancedHttpMcpClient`) dan dijawab dengan POST JSON-RPC kembali ke endpoint: `tools/call`, `tools/list`, `resources/list`, `resources/read`, dan `sampling/createMessage` (callback `onSampling`, rate limit `maxSamplingPerMinute`, default 10/menit; tanpa callback ditolak -32601, melebihi kuota ditolak -32005). Event SSE dibatasi 256 KiB secara default dan daftar diagnostik menyimpan maksimal 100 item terbaru. Stream diputus saat close dan session DELETE dicoba best-effort.

**Auth HTTP:** empat jalur, semuanya per-server di `mcp.servers[].oauth` / `headers`
(dengan SecretRef `env:VAR`, tanpa secret mentah di config):

1. **Header statis** — `headers: {Authorization: env:VAR}` untuk server ber-API-key
   (Context7, GitHub remote PAT, Slack webhook, dll.).
2. **OAuth client_credentials** (machine-to-machine) — `oauth.token_url` +
   `client_id` + `client_secret` (SecretRef); token di-cache, refresh otomatis
   satu kali setelah 401 (`McpOAuthClientCredentials`).
3. **OAuth authorization_code + PKCE** (login browser) — `oauth.grant_type:
   authorization_code`; discovery RFC 9728 → RFC 8414, dynamic client
   registration RFC 7591 (opsional, `client_id`/secret boleh kosong untuk
   public client), PKCE S256 RFC 7636, resource indicator RFC 8707 pada
   request authorize+token, refresh token, token store JSON 0600
   (`McpOAuthAuthorizationCode`). Kompatibel dengan server ber-OAuth seperti
   Google Workspace/Gmail (yang tidak menyediakan DCR — pakai client_id
   statis) dan Notion/Slack. Lihat docs/36 untuk panduan per server.
4. **OAuth device_code (RFC 8628)** (host headless tanpa browser) —
   `oauth.grant_type: device_code`; butuh `device_auth_url` + `token_url` +
   `client_id` (secret opsional). Klien mem-poll token endpoint sampai
   operator menyetujui `user_code` di `verification_uri` dari perangkat lain
   (`McpOAuthDeviceCode`; `slow_down` dihormati +5 detik, `expired_token`/
   `access_denied` gagal permanen). Cocok untuk server CLI seperti GitHub
   Copilot MCP atau server OAuth lama tanpa DCR.
5. **GET SSE resume** — client menyimpan `Last-Event-ID` dan mengirimkannya
   pada (re)connect sehingga server dapat me-resume stream notifikasi.
6. **CIMD (Client ID Metadata Documents)** — pada grant `authorization_code`,
   `client_id` boleh berupa URL HTTPS (≤2048 karakter). Dokumen metadata
   klien diambil sekali di awal alur interaktif dan divalidasi fail-closed:
   HTTP 200, ≤128 KiB, objek JSON, `client_id` di dokumen harus cocok dengan
   URL, dan `redirect_uris` (bila ada) harus memuat loopback
   `http://127.0.0.1|localhost`. `token_endpoint_auth_method` di dokumen
   menentukan metode autentikasi klien efektif bila `auth_method: auto`
   (`none`, `client_secret_post`, `client_secret_basic`). Ini membuka
   kompatibilitas dengan server yang *hanya* menerima registrasi CIMD
   (direkomendasikan spec 2025-11-25) tanpa DCR maupun client_id statis.
7. **Step-up authorization (RFC 9728 §7.5)** — bila server menjawab 403
   `insufficient_scope` (header `WWW-Authenticate: Bearer ... scope="..."`),
   `HttpMcpClient` meminta sumber token (client_credentials,
   authorization_code, maupun device_code) menaikkan scope: scope lama dan
   baru digabung (maks 32), token lama dibuang, lalu request direplay sekali
   dengan token baru. Guard + set scope yang sudah dikabulkan mencegah loop
   tanpa batas bila server tetap menolak.

**Transport legacy HTTP+SSE (spec 2024-11-05):** bila endpoint menolak
 Streamable HTTP (POST `initialize` 404/405), `HttpMcpClient` melempar
 `McpLegacySseRequired` dan `McpToolLoader` otomatis mencoba fallback
 `LegacySseMcpClient` (GET stream SSE → `event: endpoint` → POST JSON-RPC ke
 endpoint yang diumumkan server, respons dikirim lewat stream SSE yang sama).
 Status server menandai `'transport': 'legacy-sse'`. Endpoint POST wajib
 same-origin dengan baseUrl (anti exfiltration) dan output tetap dibungkus
 envelope `untrusted_data`.

**Kapabilitas prompts/resources sebagai tool agent:** server yang
 mengekspos kapabilitas `prompts`/`resources` mendapat tool tambahan
 `mcp_<id>_prompts_list`, `mcp_<id>_prompt_get`, `mcp_<id>_resources_list`,
 `mcp_<id>_resource_read` — didaftarkan hanya bila nama derived ada di
 allowlist operator DAN probe kapabilitas saat load berhasil; flag
 `expose_prompts`/`expose_resources` (default `true`) mematikan semuanya
 sekaligus. Output dibungkus envelope `untrusted_data` (parser bersama
 `McpCapabilityParser` untuk kedua transport; cap 100k karakter).

**Belum didukung:** Retry `tools/call` sengaja
 tidak transparan karena operasi bisa non-idempotent. URL HTTP
 admin-configured menolak user-info/fragment/control chars, tetapi loader
 tidak menerapkan `SsrfGuard`; hanya operator tepercaya boleh mengubah URL
 dan jaringan deployment harus membatasi egress. Jalur aktif adalah
 `http_client.dart` (`HttpMcpClient`); API standalone legacy
 `mcp/streamable_http.dart` sudah dihapus karena tidak pernah dipakai
 `McpToolLoader`.

### Tiko sebagai MCP Server

Kebalikan dari MCP client di atas: Tiko juga bisa **menjadi** server MCP sehingga AI agent lain (Claude Desktop, Hermes, editor dengan klien MCP, dll.) dapat mengendalikan Tiko secara penuh melalui protokol standar. Implementasi: `McpAgent` di `packages/agent_tools/lib/src/mcp/agent_server.dart`, diekspos lewat command CLI `tiko mcp`. Status: **Implemented (stdio + Streamable HTTP)**.

- **Transport**: JSON-RPC 2.0 newline-delimited stdio (default), atau Streamable HTTP via `tiko mcp --http [--port N] [--host H] [--token T]` (`McpHttpServer`). Log hanya boleh ke stderr — stdout murni framing JSON-RPC.
- **Handshake**: `initialize` menjawab `protocolVersion` (echo versi klien bila termasuk yang didukung, else `2024-11-05`), `capabilities: {tools: {listChanged: false}}`, `serverInfo: {name: tiko-agent, version: tikoVersion}`. `notifications/initialized` dan `notifications/cancelled` diabaikan tanpa respons. `ping` menjawab `{}`. Method/JSON tidak valid memakai error JSON-RPC standar (`-32601`/`-32700`).
- **Tools yang diekspos** (masing-masing membungkus runtime Tiko penuh, bukan mode degraded):
  - `tiko_chat {text, session_key?}` — satu turn ReAct agent loop penuh via `rt.chatWithStatus` (sesi `mcp:<session_key>`, channel `mcp`), termasuk semua tool internal, memory, skill, dan gate. Footer status jujur ditambahkan pada jawaban: `[status: ok/error; tool_calls: N; tokens: T; retryable: …]`.
  - `tiko_cancel {session_key?}` — sinyal pembatalan turn kooperatif via `rt.cancelTurn`.
  - `tiko_tools` — daftar tool internal Tiko (nama, deskripsi, level risiko) dari `rt.registry.specs`. Ini daftar kapabilitas agent loop, bukan pintu eksekusi tool tanpa gate.
  - `tiko_sessions` — daftar sesi tersimpan (id, channel, judul, jumlah turn).
  - `tiko_status` — versi runtime dan jumlah tool terdaftar.
- **Approval fail-closed**: `tiko_chat` tidak mengoper `confirm`, jadi tool berisiko masuk antrian approval dan harus disetujui secara eksplisit dengan `tiko approve <id>` di terminal Tiko (atau panel web). Ini konsisten dengan jalur headless HTTP.
- **Capabilities**: `tools: {listChanged: false}`; bila server mendefinisikan prompts, capability `prompts: {listChanged: false}` aktif dan method `prompts/list` serta `prompts/get` tersedia (render template `{{key}}`, unknown argument → `-32602`). Capability tambahan (docs/35 §3): `completions` + `logging` — method `completion/complete` (kandidat dari nilai `enum` inputSchema tool/prompt, prefix case-insensitive, cap 100 + `hasMore` + `total`, ref tak dikenal → `-32602`) dan `logging/setLevel` (level `debug`–`emergency`, terekspos `agent.logLevel`).
- **Contoh konfigurasi klien** (mis. Claude Desktop / Hermes / klien MCP lain):

```json
{
  "mcpServers": {
    "tiko": {
      "command": "tiko",
      "args": ["mcp"]
    }
  }
}
```

- **Batasan jujur**: progres turn di-stream hanya sebagai `notifications/progress` di transport stdio (di Streamable HTTP, notifikasi server-initiated saat POST direspons 202 — tidak ada streaming progress dalam respons `tools/call`); klien MCP lain tidak bisa mengintip frame tool per-tool seperti GUI web; sesi MCP terpisah dari sesi CLI/web (`mcp:` prefix) sehingga memori/riwayat lintas kanalan tidak bercampur.
### Interop eksternal: MCP Registry & A2A (v1.0)

Dua jalur interoperabilitas tambahan (audit gap 2026-12, rujuk docs/23 §5b):

- **MCP Registry (read-only + preview config)**: tool `mcp_registry_search` mencari/mengambil detail server di registry resmi `registry.modelcontextprotocol.io` — hanya https, redirect ditolak, respons dibatasi 1 MiB. Tool `mcp_registry_preview` mengambil detail satu server dan menghasilkan snippet YAML `mcp.servers` siap-tempel yang cocok dengan skema config Tiko (paket npm → stdio `npx -y pkg@ver`, pypi → stdio `uvx pkg[==ver]`, remote https → `type: http`; id disanitasi ke `[a-z][a-z0-9_-]{0,31}`; argumen `allow` wajib non-empty; `risk` medium/high). Tiko TIDAK menulis config otomatis — operator review & pasang manual ke `config/agent.yaml` (fail-closed).
- **A2A incoming server**: `tiko a2a [--port N] [--host H] [--token T]` menjalankan `A2aHttpServer` — agen lain mendelegasikan task via JSON-RPC `message/send` (satu turn Tiko penuh, sesi `a2a:*`, gate approval tetap berlaku), streaming via `message/stream` (Server-Sent Events; wajib header `Accept: text/event-stream` — else `-32602`; urutan event `submitted` → `working` → `artifact-update` → `completed`/`failed`; catatan jujur: granularitas kasar satu turn, bukan token-demi-token), discovery via `GET /.well-known/agent-card.json` (capabilities `streaming`/`pushNotifications` = true), status task via `tasks/get`. Push notifications: params `configuration.pushNotification` (fallback `metadata.pushNotificationConfig`, bentuk `{url, token?}`) → POST JSON `{taskId, state, text}` ke callback (best-effort, SSRF-guarded, tanpa redirect, timeout 10s; status push dicatat di task `push` — kegagalan tidak pernah menggagalkan hasil). Bearer token opsional (`--token`/env `TIKO_A2A_TOKEN`); tanpa token bind loopback saja. Klien `a2a_send_task` punya params opsional `push_url`/`push_token` (SSRF-checked) yang diteruskan sebagai `configuration.pushNotification`; klien discovery `a2a_agent_card` mengambil & memvalidasi agent card agen eksternal (SSRF-guarded).
- **Test**: `packages/agent_tools/test/interop_hardening_test.dart` — registry client (https-only, parse, redirect, 404), registry preview (snippet stdio/http, id tersanitasi, fail-closed tanpa allow/paket), A2A server end-to-end (card, send, tasks/get, stream 4-event SSE, stream tanpa Accept, push callback e2e, push diblokir SSRF, -32601/-32602/-32700, auth), A2A client push params, agent card tool, background subagent, sql_guard, paper_metadata, remote sandbox.

- **Test**: `packages/agent_tools/test/mcp_agent_server_test.dart` — handshake, tools/list, tools/call (sukses, tool tak dikenal, handler lempar exception), ping, -32601, notification tanpa output, -32700; `packages/agent_tools/test/mcp_guard_test.dart` — prompts/list, prompts/get, progress notification, structuredContent.

### MCP hardening v2 (client + server)

Lapisan hardening tambahan yang berlaku pada jalur client (`McpToolLoader`) maupun server (`McpAgent`), mengacu pada riset keamanan MCP (tool poisoning, rug-pull) dan spec `2025-11-25`+:

- **Screening tool poisoning (`McpToolGuard`)**: setiap tool dari server MCP eksternal diperiksa heuristik deterministik sebelum didaftarkan — karakter zero-width/bidi (termasuk tag characters `U+E0000-E007F`) yang bisa menyembunyikan instruksi, pola injeksi prompt (`ignore previous instructions`, dll.), blob base64 besar, dan perintah berbahaya (`rm -rf`, `chmod 777`, `wget`/`curl`, `eval(`/`exec(`, `nc -`). Tool yang ditandai **ditahan dari registrasi** (tidak dieksekusi) sampai operator review; hasil screening tidak dihukum, hanya menahan. Bisa dilewati secara sadar dengan config `mcp.allow_flagged_tools: true` (default `false`, fail-closed).
- **Anti rug-pull (fingerprint)**: deskripsi/skema tool per server dicatat sebagai fingerprint sha256 kanonik (JSON dengan key terurut rekursif) di `data/mcp_fingerprints.json`. Tool yang deskripsinya **berubah** antara restart dianggap rug-pull dan ditahan dari registrasi dengan status `fingerprint_changed`; tool baru tidak dianggap berubah. Commit atomik (tmp + rename) dilakukan hanya setelah registrasi server sukses; file korup diperlakukan kosong (recovery fail-open yang disengaja dan didokumentasikan).
- **Structured output**: `tools/list` mem-parse `outputSchema`; `tools/call` memvalidasi `structuredContent` sebagai Map dan mengeksposnya terpisah dari teks (`McpCallResult.structured`, `McpToolResult.structured`). Proxy tool menambahkan blok `--- structuredContent ---` (JSON ter-indent) pada output teks agar agent loop tetap bisa membacanya.
- **Lazy schema (opt-in)**: config `mcp.lazy_schemas: true` mengganti skema tool proxy dengan `{type: object, additionalProperties: true}` dan deskripsi satu baris pertama — memangkas konteks saat server punya banyak tool; server tetap memvalidasi argumen dengan skema penuh. Default `false`.
- **Elicitation (`elicitation/create`)**: request dari server ke client dijawab fail-closed — default `decline`; URL-mode wajib `https` + `expectedOrigin` cocok, else langsung ditolak. Di client stdio, handler bisa dioper ke `StdioMcpClient(onElicitation:)`; request server lain tanpa handler dijawab error `-32601` agar server tidak menggantung. Di server HTTP (`McpHttpServer`), `elicitation/create` dari agent diekspos dengan aturan URL-mode yang sama.
- **Progress notifications**: `notifications/progress` dikirim oleh server Tiko selama `tools/call` (0/1 sebelum eksekusi, 1/1 sesudah) bila request membawa `progressToken` di `_meta`. Di stdio notifikasi ditulis ke stdout; di jalur HTTP server-side notifikasi dibuang agar framing respons tetap bersih. Client stdio meng-buffer progress (cap 2000) dan menempelkannya sebagai suffix `[progress] ...` pada hasil tool.
- **Prompts (server-side)**: `tiko mcp` mendefinisikan prompts `tiko_do` dan `tiko_review`; klien MCP dapat me-list dan me-render lewat `prompts/list` / `prompts/get`.
- **Deferred jujur (sisi client)** — diperbarui fase 55: fetch prompts
  server-side dari client dan extension Tasks di sisi *client* **kini ada**
  pada `StdioMcpClient` (`packages/agent_tools/lib/src/mcp/stdio_client.dart`):
  `listPrompts()` (cap 32, nama tervalidasi), `getPrompt()` (validasi role +
  konten, cap 64 pesan / 100.000 char), `callToolAsTask()` (tools/call dengan
  `params.task`, taskId diparse dari `task.taskId`/`taskId`/structuredContent,
  tetap wajib allowlist), dan `getTask()`; test mcp_prompts_tasks_test.dart
  (fixture `tools/mock_mcp_server/server.py` diperluas aditif). OIDC discovery
  dan WWW-Authenticate incremental consent masih deferred. Di sisi *server*
  keduanya sudah ada sejak lama: Tasks extension poll-based (`tools/call` +
  `params.task` → `tasks/get`/`tasks/cancel`) dan prompts `tiko_do`/
  `tiko_review` — lihat docs/29. Catatan: method prompts/tasks baru belum
  di-wire ke `McpToolServer` interface/HTTP client dan proxy tool — additive
  di stdio client dulu.

## 5. Skills lifecycle

Skill disimpan sebagai `skills/<slug>/SKILL.md`. Runtime memuat skill dari workspace. Status di frontmatter bukan bukti approval: saat load status dinormalisasi kembali menjadi draft; status approved/trial/retired dipulihkan hanya dari ledger jika fingerprint konten masih cocok.

Lifecycle operasional: draft → scan → golden evaluation → trial/approval eksplisit → approved; skill dapat rollback atau retired. `tiko skills evaluate <slug>`, `tiko skills approve <slug>`, dan `tiko skills rollback <slug>` menggunakan `TikoRuntime` dan `SkillApprovalLedger`.

Golden evaluator membuat AgentLoop terpisah, memory in-memory terpisah, registry berisi kandidat yang diuji, dan permission gate fail-closed dengan allowlist tool yang diizinkan tugas/skill. Skill yang diedit setelah approval tidak otomatis tetap approved: fingerprint berubah berarti perlu evaluasi/approval ulang.

`SkillMetricsLedger` menyimpan `uses`, `successes`, positive/negative feedback, dan `lastUsedAt` ke `data/skill_metrics.json`. Status approval tetap menjadi tanggung jawab ledger yang berbeda. Selama operasi normal, metrik di-flush durabel (`SkillRegistry` mem-flush sink secara periodik dan `applyTurnFeedback` meng-await `flushPendingSinks()`); hanya kegagalan tulis disk yang best-effort — crash tepat setelah turn dapat menghilangkan satu event telemetri terakhir. Alur feedback 👍/👎 end-to-end (UI → REST → registry + ledger evolusi) terdokumentasi di docs/06 §4.

## 6. Batas klaim

MCP mock fixture/test bukan bukti kompatibilitas semua server vendor. Script/MCP/tool forge harus diuji terhadap sandbox host target. Skill golden tests harus punya fixtures yang nyata dan relevan; evaluasi yang tidak punya isolated evaluator harus gagal tertutup, bukan meluluskan skill berdasarkan teks hasil model saja.
