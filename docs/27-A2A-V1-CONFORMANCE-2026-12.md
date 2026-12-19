# 27 — A2A v1.0 Conformance: tasks/list, tasks/cancel, tasks/resubscribe, A2A-Version

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


> Tanggal: 2026-12 · Status: **implemented** (`packages/agent_tools/lib/src/a2a_server.dart`,
> test `packages/agent_tools/test/a2a_v1_conformance_test.dart`)
> Referensi eksternal: [A2A Protocol specification v1.0](https://a2a-protocol.org) —
> §3.1.4 `tasks/list`, §3.1.5 `tasks/cancel`, §3.1.6 `tasks/resubscribe`.

## Konteks

Server A2A standalone Tiko (`A2aHttpServer`, dijalankan via CLI `tiko a2a`)
sebelumnya hanya mendukung `message/send`, `message/stream`, dan `tasks/get`
(docs/26 §1). Audit conformance terhadap spec A2A v1.0 menemukan tiga operasi
task management yang wajib ada dan validasi header `A2A-Version`. Semuanya
kini implemented secara **additive** — tidak ada signature publik yang berubah.

## Yang ditambahkan

### `tasks/list` (spec §3.1.4)

- Filter `contextId` dan `status` (string equality).
- Paginasi cursor: `pageSize` (int, clamp 1–100, default 50) dan
  `pageToken` (offset string; tidak valid → `-32602`).
- Respons wajib sesuai spec: `nextPageToken` (`''` saat halaman habis),
  `pageSize`, `totalSize`.
- Urutan: `status.timestamp` terbaru dulu (ISO-8601 UTC), tie-break `id` desc.
- Artifacts **dihilangkan** kecuali `includeArtifacts: true`.

### `tasks/cancel` (spec §3.1.5)

- Task in-flight (ada completer pembatalan aktif) → dibatalkan: respons
  langsung berisi objek Task state `canceled`; jalur eksekusi (`message/send`
  atau `message/stream`) kemudian menulis state final `canceled` dan
  memancarkan event terminal.
- Task sudah terminal → `-32002` TaskNotCancelable.
- Task tak dikenal → `-32001` TaskNotFound.
- **Keterbukaan jujur**: handler yang kalah race pembatalan tetap berjalan di
  background sampai selesai/timeout (Dart tidak memaksa hentikan eksekusi
  tanpa isolate terpisah); hasilnya dibuang — tidak pernah tersimpan atau
  dikirim sebagai jawaban.

### `tasks/resubscribe` (spec §3.1.6)

- Sambung ulang ke aliran SSE task yang dibuat via `message/stream` dan masih
  berjalan. Wajib header `Accept: text/event-stream` (fail-closed → `-32602`).
- Event pertama **wajib** berupa objek Task (state terkini, biasanya
  `working`), lalu event status berikutnya sampai state terminal
  (`completed`/`failed`/`canceled`/`rejected`) atau `final: true`.
- Task non-streaming (dibuat via `message/send`) atau sudah terminal →
  `-32004` UnsupportedOperation (rekomendasi: `tasks/get`).
- Satu langganan aktif per task; langganan kedua → `-32004`.

### Record task in-flight `working`

Setiap `message/send`/`message/stream` kini menyimpan record task state
`working` (dengan `status.timestamp` ISO-8601 UTC dan `contextId`) sebelum
handler berjalan, sehingga `tasks/get`, `tasks/list`, dan `tasks/cancel`
melihat task sejak awal — bukan hanya setelah selesai.

### Header `A2A-Version`

- Tidak ada / kosong → permissive (asumsi klien 0.3, sesuai spec).
- Diisi dan major ≠ 1 (atau format tidak valid) → HTTP 400 dengan error
  JSON-RPC `-32600`.

### Agent Card

Kini memuat `preferredTransport: 'JSONRPC'` (rekomendasi discovery spec v1.0).

## Kode error yang dipakai

| Kode | Arti |
|---|---|
| `-32001` | TaskNotFound |
| `-32002` | TaskNotCancelable |
| `-32004` | UnsupportedOperation (resubscribe ke task non-streaming/terminal) |
| `-32600` | Invalid Request (header `A2A-Version` tidak didukung) |
| `-32601` | Method not found |
| `-32602` | Invalid params (termasuk `Accept` SSE hilang, `pageToken` rusak) |
| `-32700` | Parse error |

## Batasan jujur

- Granularitas tetap **satu turn utuh** per handler (bukan token-demi-token).
- Resubscribe hanya untuk task streaming; tidak ada replay event lama di luar
  event yang belum dikonsumsi (buffer single-subscription sejak awal turn).
- Pembatalan bersifat kooperatif (lihat catatan jujur di atas).
- Binding HTTP+JSON/REST (A2A v1.0, routes tanpa prefix `/v1`, error google.rpc.Status) sudah ada; yang tetap tidak ada: binding gRPC (konvensi repo tanpa dependensi baru).
- ~~Bearer token statis satu-server; belum ada per-client auth scheme.~~
  **Per-client auth kini ada** (docs/26 §1): API key dengan segmen identitas
  `key:role:client` di `TIKO_API_KEYS` mendapat namespace terpisah — task
  A2A di-isolasi per klien (tasks/get/list/cancel/resubscribe klien lain
  dikembalikan -32001 tanpa membocorkan keberadaan) dan sesi obrolan
  diberi namespace `a2a:<client>:<context>` (userKey `a2a:<client>`).
  Klien default (Bearer token utama) mempertahankan perilaku lama
  (`a2a:<context>`); API key tanpa segmen identitas mendapat id
  deterministik `key-<12 hex sha256(key)>` — isolasi tetap terjadi tanpa
  konfigurasi tambahan. Yang belum: OAuth per-klien dan rate-limit per
  klien.

## Endpoint daemon `/v1/a2a` (agent_gateway)

Endpoint embedded di daemon utama (`agent_gateway`, docs/26 §1) kini
**sejajar** dengan server standalone: `tasks/list`, `tasks/cancel`,
`tasks/resubscribe`, record `working` ber-timestamp, header `A2A-Version`,
dan `preferredTransport: 'JSONRPC'` di agent card — dengan semantik yang sama
(docs/27). Perbedaan yang tersisa (jujur):

- Push notification callback belum ada di endpoint daemon (`pushNotifications:
  false` di card-nya); tersedia di server standalone `tiko a2a`.
- Artifacts `message/send` daemon tidak menyertakan `artifactId`/`name`
  (bentuk lama yang masih dipertahankan demi kompatibilitas test/klien).
- Pembatalan daemon juga kooperatif; handler yang kalah race tetap berjalan
  dan hasilnya dibuang.

## Verifikasi

- `dart analyze --fatal-warnings` di `packages/agent_tools`: 0 issue.
- `dart test` di `packages/agent_tools`: 750 test lolos, termasuk 10 test baru
  `a2a_v1_conformance_test.dart`.
- Paritas endpoint daemon: `dart analyze --fatal-warnings` + `dart test` di
  `packages/agent_gateway` (489 test lolos, termasuk 6 test conformance baru
  di `http_api_a2a_test.dart`).
- `python3 scripts/audit_empty_catch.py .`: PASS (146 catch bertanda
  best-effort).

## Lampiran — AST-lite chunking (R6 lanjutan, docs/22 §3)

Setelah conformance A2A v1.0, gap AST chunking dari audit (docs/23 item 3)
ditutup sejauh mungkin tanpa dependency baru:

**Pembaruan status (2026-12-19, docs/129):** untuk file Dart kini dipakai
**full AST via `package:analyzer`** (`agent_tools` menambah dependency
`analyzer: ^12.1.0`, SDK minimal Dart 3.9). Isi lampiran di bawah adalah arsip
historis AST-lite; untuk bahasa non-Dart AST-lite brace-depth masih dipakai.

- `code_search_tool.dart` kini sadar **brace depth**: batas region definisi
  ditutup saat kurung kembali seimbang (bukan sekadar baris definisi
  berikutnya), string literal satu baris dan komentar `//` dilucuti sebelum
  penghitungan kurung, dan baris kontrol (`if (...) {`, `while (...) {`,
  `catch (...) {`, dsb.) tidak lagi dianggap definisi (false positive lama).
- Definisi hanya diakui di depth ≤ 1 (top-level / anggota class); kurung
  yatim diabaikan (fail-open deterministik); region tanpa penutup seimbang
  berakhir di definisi berikutnya / EOF.
- Keterbukaan jujur: ini bukan parser AST per-bahasa — string multiline
  (`'''`) dan raw string belum ditangani sempurna; tree-sitter tetap tidak
  dipakai karena konvensi repo tanpa dependensi baru.
- Verifikasi: `dart analyze --fatal-warnings` + `dart test` di
  `packages/agent_tools` (750+ test, termasuk 3 test AST-lite baru dan 1
  ekspektasi region yang diperbarui ke batas seimbang).
