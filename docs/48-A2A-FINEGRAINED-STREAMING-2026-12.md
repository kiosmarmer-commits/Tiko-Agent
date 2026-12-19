# 48 — A2A Fine-Grained Streaming & Progres Swarm Live (Desember 2026)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## Latar belakang

Sebelumnya, streaming A2A (`message/stream` SSE) bergranularitas kasar: handler
Tiko berjalan satu turn utuh, jadi klien hanya menerima `submitted` → `working`
→ artifact (hasil final) → terminal. Demikian pula papan Swarm/Mission Control
hanya mengetahui lifecycle node (`node_started`/`node_finished`) — tidak ada
visibilitas tool apa yang sedang dijalankan sebuah node. Batch 2 dari rencana
docs/46 menutup kedua gap ini.

## 1. A2A fine-grained progress (`agent_tools`)

### Desain

- `A2aProgressSink` — sink progres per-task dengan API minimal:
  - `toolStart(String toolName)` — tool mulai dieksekusi.
  - `textDelta(String delta)` — delta teks (di-buffer ≥120 karakter, atau
    terkirim saat `flush()` sebelum event terminal/artifact).
  - `phase(String label)` — penanda fase bebas (mis. "menganalisa").
  Penulisan ke response bersifat sinkron FIFO tanpa `await flush()` sendiri
  (flush konkuren pada HttpResponse yang sama bisa menggantung; data
  didorong keluar oleh `await emit(...)` alur utama, dan `bufferOutput =
  false` langsung mengalirkan tiap tulisan) — kegagalan jaringan tidak
  pernah menggagalkan handler.
- `A2aHttpServer.fineGrainedHandler` (opsional, additive) — bila diisi,
  menggantikan `handler` dan menerima `A2aProgressSink? progress`. Path
  non-streaming (`message/send`) memberi sink null.
- Bentuk event (konsisten A2A v1.0): `status-update` state `working` dengan
  `status.message.parts[0] = {kind: 'data', data: {progress: 'tool_start' |
  'text' | 'phase', ...}}` + `timestamp` ISO-8601 UTC.
- Event progres ikut masuk buffer replay `_inflightEvents`, sehingga
  `tasks/resubscribe` juga menerima progres yang terlewat.

### Wiring

- `apps/tiko/bin/tiko.dart` (`tiko a2a`): handler kini memakai
  `fineGrainedHandler` dan meneruskan `chatWithStatus(onTextDelta: ...,
  onToolStart: ...)` ke sink — delta teks dan tool start turn agent langsung
  mengalir ke klien A2A.

## 2. Progres per-node swarm (`tiko_runtime`)

- `SwarmControl.nodeProgress(runId, nodeId, {tool, phase})` — catat tool/fase
  live pada `TeamNodeLive` (`current_tool`, `current_phase`,
  `last_event_at` di snapshot JSON) dan persist atomik lintas proses. Node tak
  dikenal diabaikan (never-raises). `nodeFinished` membersihkan field live.
- `bot_team.dart` — `memberTurn` meneruskan `onToolStart` dari
  `chatWithStatus`: setiap tool yang dijalankan anggota tim memancarkan event
  `team.node_progress` (`run_id`, `node`, `agent`, `tool`) ke event bus DAN
  memperbarui snapshot swarm.

## 3. Konsumen

- **GUI (`agent_flutter`)**: Papan Swarm menampilkan chip `⚙ <tool>` dan fase
  live pada node `running`; perbaikan wiring kunci `agent` (snapshot produksi)
  dengan fallback `agent_id`. Snapshot dipolling otomatis setiap 3 detik selama
  route swarm terbuka (pola yang sama dengan Mission Control).
- **SDK (`tiko_sdk`)**: `TikoTeams.swarmRun(runId)` — snapshot satu run
  (filter klien-side); event real-time `team.node_progress` mengalir lewat
  `TikoStream.events` (WS `/v1/stream`) tanpa API baru.
- **Gateway**: tanpa perubahan — snapshot swarm tersedia via
  `GET /v1/swarm/snapshot`, event via WS broadcast yang sudah ada.

## 4. Test

- `agent_tools/test/a2a_fine_grained_test.dart` — SSE memuat event progres
  `tool_start`/`phase`/`text` (buffer + flush sebelum artifact), terminal
  `completed`, fallback handler lama tanpa progres, sink null di path
  non-streaming, dan assert konstruktor tanpa handler.
- `tiko_runtime/test/swarm_control_test.dart` — `nodeProgress` tercatat di
  objek live + snapshot JSON, dibersihkan oleh `nodeFinished`, never-raises
  untuk node tak dikenal.
- `apps/agent_flutter/test/swarm_board_view_test.dart` — chip progres live
  tampil pada node running, tidak pada node lain.

## 5. Keterbukaan (batasan yang jujur)

- Granularitas progres bergantung handler: runtime Tiko memancarkan
  `tool_start` (per tool call) dan delta teks ter-buffer (~120 karakter);
  bukan token-demi-token.
- Progres A2A hanya mengalir di path streaming (`message/stream`,
  `message:stream` REST, replay `tasks/resubscribe`); `message/send`
  non-streaming tetap request-response murni.
- Polling snapshot GUI bersifat poll (3 detik), bukan push; event real-time
  tersedia via WS `/v1/stream`.
