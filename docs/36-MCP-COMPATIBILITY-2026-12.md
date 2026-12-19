# 36 — Kompatibilitas MCP Eksternal (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Status: **Implemented** untuk jalur yang didokumentasikan; item "belum
didukung" eksplisit di §5. Dokumen ini adalah panduan operator untuk
menghubungkan Tiko ke server MCP eksternal populer, plus matriks jujur atas
apa yang kompatibel dan apa yang belum.

## 1. Dasar spesifikasi

Tiko mendukung dua transport client MCP:

- **stdio** (`StdioMcpClient`): child process lokal, wajib sandbox OS,
  env per-server via SecretRef, framing JSONL + `Content-Length`,
  negosiasi `server/discover` (2026-07-28) → fallback `initialize`
  (2025-11-25). Detail: docs/03 §Stdio.
- **Streamable HTTP** (`HttpMcpClient`): session id, JSON tunggal/batch,
  SSE pada POST, GET SSE opsional dengan resume `Last-Event-ID`,
  retry read-only 0–3, stateless 2026-07-28 dengan header
  `Mcp-Method`/`Mcp-Name`. Detail: docs/03 §Streamable HTTP.

Auth mengikuti kebutuhan server (lihat docs/03 §Auth HTTP untuk mekanisme
lengkap):

| Kebutuhan server | Mekanisme Tiko | Konfigurasi |
|---|---|---|
| API key / bearer statis | header SecretRef | `headers: {Authorization: env:VAR}` |
| Machine-to-machine OAuth | client_credentials | `oauth: {token_url, client_id, client_secret: env:VAR, scopes}` |
| Login browser per-user | authorization_code + PKCE | `oauth: {grant_type: authorization_code, ...}` |
| Registrasi klien otomatis | DCR RFC 7591 | biarkan `client_id` kosong; discovery RFC 9728→8414 mencari `registration_endpoint` |

Alur authorization_code mengikuti rantai spec MCP authorization
(2025-06-18 → 2025-11-25): metadata protected resource (RFC 9728) →
metadata authorization server (RFC 8414 atau OIDC Discovery) →
registrasi klien (DCR RFC 7591, masih jalur fallback valid per spec
2025-11-25 yang menurunkannya dari SHOULD ke MAY demi CIMD) →
authorization endpoint dengan PKCE S256 (RFC 7636) + resource indicator
(RFC 8707, wajib pada request authorize dan token) → tukar code →
refresh token → token store JSON mode 0600. Implementasi:
`packages/agent_tools/lib/src/mcp/oauth_authcode.dart`.

## 2. Matriks kompatibilitas server populer

| Server | Transport | Auth | Status di Tiko | Catatan |
|---|---|---|---|---|
| GitHub lokal (`ghcr.io/github/github-mcp-server`) | stdio (docker) | PAT via env | ✅ Siap | `env: GITHUB_PERSONAL_ACCESS_TOKEN: env:GITHUB_PAT` |
| GitHub remote (`api.githubcopilot.com/mcp/`) | http | PAT bearer | ✅ Siap | Header `Authorization: env:GITHUB_MCP_PAT`; OAuth per-user memakai alur §3 |
| Context7 (`mcp.context7.com/mcp`) | http | API key | ✅ Siap | `Authorization: env:CONTEXT7_API_KEY` (nilai `Bearer <key>` diisi env) atau header `CONTEXT7_API_KEY` |
| Filesystem (`@modelcontextprotocol/server-filesystem`) | stdio (npx) | — | ✅ Siap | Sandbox private workspace + roots |
| Playwright (`@playwright/mcp`) | stdio (npx) | — | ✅ Siap | Butuh browser runtime di dalam sandbox |
| Memory / Sequential Thinking / Fetch | stdio (npx/uvx) | — | ✅ Siap | Tanpa kredensial |
| Brave Search (`@modelcontextprotocol/server-brave-search`) | stdio (npx) | env API key | ✅ Siap | `env: BRAVE_API_KEY: env:BRAVE_API_KEY` |
| Gmail resmi Google (`gmailmcp.googleapis.com/mcp/v1`) | http | OAuth per-user | ✅ Siap (§3) | Google **tidak** menyediakan DCR — wajib `client_id` + `client_secret` statis dari Google Cloud Console, `auth_method: post` |
| Google Workspace lain (Drive, Calendar, Sheets) | http | OAuth per-user | ✅ Siap (§3) | Pola sama dengan Gmail |
| Notion (`mcp.notion.com/mcp`) | http | OAuth + DCR | ✅ Siap (§3) | DCR didukung server — `client_id` boleh kosong |
| Slack | http | OAuth per-user | ✅ Siap (§3) | client_id + secret statis dari app Slack |
| Server legacy HTTP+SSE (spec 2024-11-05) | http (legacy) | per server | ✅ Siap (§3.6) | Fallback otomatis saat POST `initialize` ditolak 404/405 |
| Server OAuth device-code (RFC 8628) | http | device code | ✅ Siap (§3.7) | Host headless tanpa browser |
| Server OAuth CIMD-only | http | CIMD | ✅ Siap (§3.8) | `client_id` = URL dokumen metadata klien (HTTPS ≤2048) |

Catatan umum: maksimal 8 server per runtime, allowlist tool eksplisit
wajib, risk minimal `medium`, screening tool poisoning aktif
(`McpToolGuard`), anti rug-pull via fingerprint. Konvensi keamanan ini
tidak dapat dilonggarkan per server.

## 3. Contoh konfigurasi per pola auth

Semua secret ditulis sebagai SecretRef `env:NAMA_VAR` di
`config/agent.yaml`; nilai plaintext hidup di env file 0600
(`dataDir/gateway.env`, dikelola GUI/onboarding).

### 3.1 stdio + env (GitHub lokal)

```yaml
mcp:
  servers:
    - id: github-local
      type: stdio
      command: docker
      args: [run, -i, --rm, -e, GITHUB_PERSONAL_ACCESS_TOKEN,
             ghcr.io/github/github-mcp-server]
      env:
        GITHUB_PERSONAL_ACCESS_TOKEN: env:GITHUB_PAT
      allow: [search_repositories, get_issue, create_pull_request]
      risk: high
```

### 3.2 http + header statis (Context7)

```yaml
mcp:
  servers:
    - id: context7
      type: http
      url: https://mcp.context7.com/mcp
      protocol_version: 2025-11-25
      headers:
        Authorization: env:CONTEXT7_AUTH_HEADER   # nilai: Bearer ck-...
      allow: [resolve-library-id, query-docs]
      risk: medium
```

### 3.3 http + OAuth client_credentials (machine-to-machine)

```yaml
mcp:
  servers:
    - id: corp-mcp
      type: http
      url: https://mcp.corp.example.com/mcp
      oauth:
        token_url: https://auth.corp.example.com/oauth2/token
        client_id: tiko-agent
        client_secret: env:CORP_MCP_CLIENT_SECRET
        scopes: [mcp:tools]
      allow: [query_data]
      risk: high
```

### 3.4 http + OAuth authorization_code (Gmail resmi Google)

Google Workspace MCP servers tidak menyediakan Dynamic Client
Registration (dokumentasi Google Cloud: *"Google and Google Cloud remote
MCP servers don't support Dynamic Client Registration or OAuth Client ID
Metadata Documents"*), jadi `client_id` + `client_secret` statis dari
Google Cloud Console wajib diisi, dan redirect URI `http://localhost:<port>`
(tipe klien Desktop) didaftarkan di konsol.

```yaml
mcp:
  servers:
    - id: gmail
      type: http
      url: https://gmailmcp.googleapis.com/mcp/v1
      oauth:
        grant_type: authorization_code
        client_id: <CLIENT_ID>.apps.googleusercontent.com
        client_secret: env:GMAIL_OAUTH_CLIENT_SECRET
        scopes: [https://mail.google.com/]
        auth_method: post          # Google menerima client_secret di body
      allow: [send_email, list_threads]
      risk: high
```

Saat pertama dijalankan, Tiko membuka browser untuk consent Google,
menukar code via token endpoint (PKCE S256 + `resource` RFC 8707), lalu
menyimpan access/refresh token di
`<dataDir>/mcp_oauth_gmail.json` (mode 0600). Sesi berikutnya tidak butuh
login ulang selama refresh token valid.

### 3.5 http + OAuth dengan DCR (Notion)

```yaml
mcp:
  servers:
    - id: notion
      type: http
      url: https://mcp.notion.com/mcp
      oauth:
        grant_type: authorization_code   # client_id kosong → DCR RFC 7591
        scopes: []
      allow: [search, fetch]
      risk: high
```

Discovery RFC 9728 menemukan `authorization_servers` Notion, membaca
`registration_endpoint`, mendaftarkan klien publik Tiko, lalu melanjutkan
alur PKCE standar. Bila server tidak mempublikasikan metadata, isi
`authorization_url`/`token_url`/`registration_url` manual.

GUI (`mcp_config_manager`) mengekspos semua field ini
(`oauth_grant_type`, `oauth_server_url`, `oauth_authorization_url`,
`oauth_registration_url`, `oauth_device_auth_url`, `oauth_redirect_port`,
`oauth_auth_method`, `oauth_use_discovery`, `oauth_use_pkce`) dan
memindahkan secret plaintext ke env file 0600 secara otomatis.

### 3.6 http + transport legacy HTTP+SSE (spec 2024-11-05)

Server yang belum mengadopsi Streamable HTTP (masih memakai pasangan
GET-SSE + POST terpisah dari spec 2024-11-05, mis. implementasi SDK lama)
tidak butuh konfigurasi khusus: tulis saja `type: http` seperti biasa.
Bila POST `initialize` ditolak 404/405, loader otomatis mencoba transport
legacy (`LegacySseMcpClient`) dan status server menandai
`'transport': 'legacy-sse'`. Kendala keamanan: endpoint POST harus
same-origin dengan URL yang dikonfigurasi (server tidak bisa mengarahkan
POST ke host lain) dan seluruh output tetap melewati envelope
`untrusted_data`.

### 3.7 http + OAuth device code (RFC 8628, host headless)

Untuk deployment tanpa browser lokal (server, container, SSH):

```yaml
mcp:
  servers:
    - id: ghdev
      type: http
      url: https://mcp.githubcopilot.example.test/mcp
      oauth:
        grant_type: device_code
        device_auth_url: https://github.com/login/device/code
        token_url: https://github.com/login/oauth/access_token
        client_id: tiko-cli
        scopes: [repo]
      allow: [list_prs]
      risk: high
```

Saat start, Tiko meminta `device_code` + `user_code`, lalu mem-poll token
endpoint. Operator membuka `verification_uri` dari perangkat lain
(ponsel/laptop) dan memasukkan `user_code`. `slow_down` dihormati (+5
detik), `expired_token`/`access_denied` gagal permanen dengan pesan jelas.
`client_secret` tetap opsional (confidential client) via SecretRef.

### 3.8 http + OAuth CIMD (Client ID Metadata Documents)

Untuk server yang *hanya* menerima registrasi CIMD (metode yang
direkomendasikan spec 2025-11-25): `client_id` ditulis sebagai **URL
HTTPS** dokumen metadata klien (maksimal 2048 karakter):

```yaml
mcp:
  servers:
    - id: acme
      type: http
      url: https://mcp.acme.example/mcp
      oauth:
        grant_type: authorization_code
        client_id: https://mcp.acme.example/.well-known/oauth-client
        scopes: [read]
      allow: [search]
      risk: high
```

Di awal alur interaktif Tiko mengambil dokumen dari URL tersebut dan
memvalidasinya fail-closed: HTTP 200, ≤128 KiB, objek JSON, `client_id` di
dokumen harus cocok dengan URL, dan `redirect_uris` (bila ada) harus
memuat loopback `http://127.0.0.1|localhost` (syarat redirect Tiko).
`token_endpoint_auth_method` di dokumen menentukan metode autentikasi
efektif bila `auth_method: auto` (`none`, `client_secret_post`,
`client_secret_basic`). DCR dan client_id statis tetap didukung sebagai
jalur fallback yang valid per spec.

### 3.9 http + step-up authorization (RFC 9728 §7.5)

Bila server menjawab **403 `insufficient_scope`** (header
`WWW-Authenticate: Bearer error="insufficient_scope", scope="..."`),
`HttpMcpClient` otomatis: mem-parse scope yang diminta, meminta sumber
token (client_credentials / authorization_code / device_code) menggabungkan
scope lama + baru (maksimal 32, masing-masing ≤128 karakter), membuang
token lama, lalu me-replay request sekali dengan token baru. Guard
`_stepUpInProgress` + set scope yang sudah dikabulkan mencegah loop tanpa
batas bila server tetap menolak — request berikutnya gagal dengan 403
yang diteruskan apa adanya. Tidak perlu konfigurasi tambahan.

### 3.10 http + XAA / Cross App Access (leg-2, `id_jag`)

Untuk server di balik IdP enterprise (pola
[draft-ietf-oauth-cross-app-access](https://datatracker.ietf.org/doc/draft-ietf-oauth-cross-app-access/)):
**Leg 1** — ID-JAG (Identity Assertion Authorization Grant, JWT singkat)
diterbitkan IdP enterprise; Tiko tidak pernah meminta kredensial IdP
mentah — ID-JAG disediakan operator via SecretRef. **Leg 2** — Tiko
menukar ID-JAG di authorization server resource:

```yaml
mcp:
  servers:
    - id: acme-enterprise
      type: http
      url: https://mcp.acme.example/mcp
      oauth:
        grant_type: id_jag
        token_url: https://as.acme.example/token   # resource AS
        client_id: tiko-app
        id_jag: env:TIKO_ID_JAG                    # dari IdP enterprise
        scopes: [read]
      allow: [search]
      risk: high
```

Grant yang dikirim: `grant_type =
urn:ietf:params:oauth:grant-type:id-jag` + `assertion` + `client_id` +
`resource` (RFC 8707). Token di-cache sampai `expires_in`; `invalidate()`
memaksa penukaran ulang (ID-JAG baru dari operator). Autentikasi klien
di resource AS: `auth_method: none|post|basic` (default `none`).

Selain itu, alur `authorization_code` kini **memvalidasi `iss`
(RFC 9207)** pada authorization response terhadap issuer dari metadata
AS (RFC 8414); tanpa metadata, origin endpoint otorisasi dipakai —
ketidakcocokan gagal fail-closed (`iss_mismatch`, mix-up defense).

## 4. Verifikasi

- Parser config: `packages/tiko_runtime/test/tiko_config_test.dart`
  (test `mcp oauth authorization_code*`, `mcp oauth device_code*`).
- Round-trip GUI + paritas parser: `mcp_config_manager_test.dart`.
- Loader menerima bentuk oauth emission: `mcp_and_search_test.dart`.
- Engine OAuth: `packages/agent_tools/test/mcp_oauth_test.dart`,
  `mcp_oauth_authcode_test.dart`, `mcp_oauth_device_test.dart`,
  `oauth_connection_test.dart`.
- CIMD + step-up: `mcp_oauth_cimd_test.dart` (TLS loopback self-signed),
  `mcp_oauth_stepup_test.dart` (client_credentials, authorization_code
  via refresh, parser header, e2e 403 → step-up → replay).
- Transport legacy + fallback loader: `mcp_legacy_sse_test.dart`.
- Tool prompts/resources: `mcp_extras_tools_test.dart`.

## 5. Belum didukung (jujur)

Tidak ada gap kompatibilitas MCP terdokumentasi yang tersisa — semua
kategori dari matriks §2 berstatus ✅ Siap. Catatan keterbatasan yang
tidak menghalangi kompatibilitas:

- Retry `tools/call` sengaja tidak transparan (operasi bisa
  non-idempotent); request yang gagal 403 setelah step-up diteruskan apa
  adanya alih-alih diulang tanpa batas.
- CIMD diuji terhadap draft
  (draft-ietf-oauth-client-id-metadata-document); penomoran RFC final
  bisa berubah bila spec diumumkan resmi.
- XAA didukung **leg-2 saja** (`id_jag` grant di resource AS, §3.10).
  Leg-1 (penerbitan ID-JAG oleh IdP enterprise) berada di luar Tiko —
  ID-JAG disediakan operator via SecretRef; ID-JAG singkat (~5 menit)
  berarti penukaran ulang berkala butuh mekanisme operator.
- RFC 9207 `iss` divalidasi hanya bila authorization server mengirimnya
  (server yang tidak mengirim tidak bisa divalidasi — perilaku spec).

## 6. Referensi

- MCP Authorization (2025-11-25):
  <https://modelcontextprotocol.io/specification/2025-11-25/basic/authorization>
- RFC 9728 (Protected Resource Metadata), RFC 8414 (Authorization Server
  Metadata), RFC 7591 (Dynamic Client Registration), RFC 7636 (PKCE),
  RFC 8707 (Resource Indicators), RFC 8628 (Device Authorization Grant).
- CIMD: <https://datatracker.ietf.org/doc/draft-ietf-oauth-client-id-metadata-document/>
- GitHub MCP server: <https://github.com/github/github-mcp-server>
- Context7 remote MCP: <https://github.com/upstash/context7>
- Gmail / Google Workspace MCP: Google Cloud console OAuth client setup
  (tanpa DCR/CIMD).
