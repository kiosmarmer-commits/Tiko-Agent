# docs/76 — Review Keamanan & Wiring Batch 2026-12 (B)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tindak lanjut [docs/75](75-WIRING-AUDIT-2026-12.md): empat perubahan dalam satu
batch — paritas slash command TUI, endpoint draft listing REST, penghapusan
endpoint legacy, dan review keamanannya.

## 1. Slash command TUI baru (paritas lokal ↔ remote)

Perintah yang sebelumnya dijanjikan Hermes-parity tapi tidak ditangani kini
wired penuh — handler TUI mode lokal (`rt.*`) dan mode remote
(`TikoRemoteClient.*`), terdaftar di `SlashCommandRegistry.builtin` sehingga
autocomplete + `/help` konsisten:

| Perintah | Mode lokal | Mode remote |
|---|---|---|
| `/insights [hari]` | `rt.usageInsights(days:)` | `GET /v1/insights?days=` |
| `/history [n]` | `rt.sessions.recent('cli:default')` | `GET /v1/sessions/<id>/messages` |
| `/memory <query>` | `rt.listMemories()` + filter | `GET /v1/memories` + filter |
| `/skills` | `rt.skills.active` | `GET /v1/skills` |
| `/pause [alasan]` | `rt.estop.engage()` | `POST /v1/estop {engaged:true}` |
| `/resume` | `rt.estop.release()` | `POST /v1/estop {engaged:false}` |

Keputusan desain:

- Formatter (`formatInsightsLines` dst.) murni dan diuji di
  `apps/tiko/test/tiko_cli_test.dart` — output lokal dan remote identik
  (`insightsFormatTerminal` diekspor ulang dari barrel tiko_runtime).
- `/pause` tanpa alasan memakai default `jeda via TUI` (endpoint daemon
  menolak engage tanpa `reason`, fail-closed).
- `TikoRemoteClient` tidak pernah menelan error: daemon lama tanpa endpoint
  melempar `HttpException` yang ditampilkan TUI sebagai `error: ...` —
  pengguna tahu fitur tidak tersedia, bukan diam.

## 2. `POST /v1/listing/draft` (docs/73 jalur B, REST)

- **Provider injection** di `http_api.dart` (pola `decideApproval`):
  callback null → **501 `not_implemented`** (fail-closed; operator wajib
  mengaktifkan `agent.listing_draft: true`).
- `agentd` memanggil `ListingDraftTool` dengan `ToolContext` sesi
  `api:listing-draft` dan workspace runtime yang sama — paket draft
  identik dengan hasil tool di sesi chat, tersimpan di
  `<workspace>/.listing_draft/drafts.json`.
- `ArgumentError`/`StateError` dari tool → **400 `invalid_request`**;
  endpoint tidak pernah melakukan jaringan (generator + deep link saja).
- GUI: route `AppRoute.listingDraft` (Advanced-only, tidak masuk
  `kSimpleRoutes`), halaman form → preview paket per platform dengan
  tombol deep-link (`safeExternalUri` membatasi http/https).
  501/400 diangkat jadi `ApiError` dan ditampilkan sebagai banner error.

## 3. Penghapusan `POST /v1/confirm`

Endpoint legacy konfirmasi approval tidak dipakai klien mana pun (GUI/REST
memakai `POST /v1/approvals/<id>` — docs/75 §3). Dihapus: kini 404, test
penghapusannya di `http_api_approval_test.dart` (helper `requestRaw`),
tabel endpoint docs/05 diperbarui.

## 4. Review keamanan

- **Auth**: semua endpoint baru berada di belakang auth middleware yang
  sama (`Authorization: Bearer` / API key) — tidak ada jalur tanpa token.
- **Input**: body listing draft divalidasi tool (name wajib, price >= 0,
  condition/platform dari set tertutup, ukuran store dibatasi 200 draft);
  error validasi → 400, bukan 500.
- **Egress**: `ListingDraftTool` murni lokal (tanpa HTTP); halaman GUI
  membuka deep-link via `safeExternalUri` (http/https saja, memblokir
  `file:`/`javascript:`).
- **ESTOP**: engage tanpa `reason` ditolak daemon (400) — `/pause` TUI
  selalu mengirim alasan (default eksplisit).
- **Fail-closed**: fitur off (`agent.listing_draft` false, daemon lama,
  callback null) selalu menghasilkan 501/error yang terlihat, tidak pernah
  fallback diam-diam.

## 5. Pengujian

- `packages/agent_gateway`: `http_api_gui_parity_test.dart` (listing draft
  200/400/501), `http_api_approval_test.dart` (/v1/confirm → 404).
- `packages/tiko_runtime`: `remote_cloud_test.dart` (insights/memories/
  sessionMessages/skills/estop).
- `apps/tiko`: `tiko_cli_test.dart` (registry 16 perintah, parser, formatter,
  paritas `/s`).
- `apps/agent_flutter`: `listing_draft_repository_test.dart` (fake agentd
  sukses/400-payload/501).
