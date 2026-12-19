# 46 — Feature Batch: Bedrock Streaming, TTS Wiring, MCP Marketplace, Swarm Board (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


**Status:** Implemented (per bagian lihat §Status).
**Branch:** `vibe/feature-batch-017917`.

Batch ini menutup empat rekomendasi prioritas hasil gap analysis pasca-PR #375,
ditambah sejumlah perbaikan "fitur belum sempurna" yang menyertainya. Semua
perubahan bersifat additive dan fail-closed.

## 1. Bedrock streaming (Converse eventstream)

Sebelumnya `BedrockProvider.capabilities.streaming = false` dengan komentar
"intentionally unsupported". Kini:

- `packages/agent_providers/lib/src/bedrock_eventstream.dart` — decoder biner
  AWS eventstream (prelude 12 byte: `total_len`/`headers_len`/`prelude_crc`,
  header 9 tipe nilai, payload JSON, `message_crc` di akhir frame), CRC-32
  IEEE. Frame rusak → event `{'error': ...}`, tidak pernah melempar asersi.
- `bedrock_provider.dart` — `chat()` beralih ke `_chatStream` saat
  `req.stream` (endpoint `POST /model/{modelId}/converse-stream`, SigV4 atas
  path stream). Event `contentBlockDelta` mengalir sebagai `LlmTextDelta`;
  fragmen `toolUse.input` (JSON string parsial) di-buffer per
  `contentBlockIndex` dan di-decode saat `messageStop`; exception eventstream
  → `LlmError`; stream berakhir tanpa `messageStop` → `LlmError` (jujur,
  bukan sukses diam-diam).
- Capability streaming kini `true` (runtime + default konstruktor).
- Test: `packages/agent_providers/test/bedrock_stream_test.dart` (encoder
  frame uji, vektor CRC-32 `0xCBF43926`, delta teks, toolUse fragmen,
  exception, CRC korup, jalur non-stream tetap JSON).

## 2. TTS: katalog → runtime → tool → REST

`rt.voiceProvider` sebelumnya mati (tidak dikonsumsi siapa pun). Kini:

- Bug factory: `deepinfra` ada di katalog `TtsProviderCatalog` tapi melempar
  di `TtsProviderFactory` — diperbaiki (`OpenAiTtsProvider` baseUrl
  `https://api.deepinfra.com/v1/openai`, model `hexant/inflect-2`).
- Tool baru `tts_speak` (`packages/tiko_runtime/lib/src/tts_speak_tool.dart`):
  args `{text ≤4096, voice?, model?, filename?}`, output
  `<workspace>/voice/<nama>.mp3` (cap 20 MiB, dedupe suffix `_1..`,
  sanitasi filename anti-traversal). Fail-closed: didaftarkan hanya saat
  `voice.tts_provider` dikonfigurasi.
- Endpoint gateway: `GET /v1/voice/tts/providers` (katalog + penanda
  `active`) dan `POST /v1/voice/tts` (`{text, voice?, model?}` →
  `{ok, audio_base64, bytes, format}`). Callback null → 501.
- Wiring agentd: keduanya terhubung ke `rt.voiceProvider` (resolusi saat
  call-time, bukan saat boot).

## 3. MCP marketplace (backend + GUI)

- `registry_client.dart`: payload preview kini memuat `entry` terstruktur
  (`{type: stdio, command, args}` / `{type: http, url}`) sehingga GUI bisa
  memasang tanpa parsing YAML.
- Endpoint: `GET /v1/mcp/registry/search?q=&limit=&name=` (limit clamp
  1–25) dan `POST /v1/mcp/registry/preview` (`{name, allow (non-empty),
  risk, enabled}`).
- GUI `apps/agent_flutter/lib/ui/mcp_marketplace_view.dart` (route
  `MCP marketplace`, section Connections): pencarian → dialog preview
  (allowlist tool dipisah koma wajib, pilihan risk) → dialog konfirmasi
  dengan snippet YAML + catatan → **Pasang** membangun body upsert
  `{id, ...entry, allow, risk, enabled}` dan mengirim via
  `POST /v1/mcp/config` — jalur yang sama dan diaudit dengan wizard MCP.
  Anti rug-pull dipertahankan: tidak ada penulisan config di luar
  `mcpConfigWriter`; pemasangan selalu butuh konfirmasi operator.

## 4. Swarm board GUI

- GUI `apps/agent_flutter/lib/ui/swarm_board_view.dart` (route
  `Swarm board`, section Agents): render `GET /v1/swarm/snapshot`
  (persist `data/swarm/snapshot.json`) — kartu per run (goal, status,
  run/team id, jumlah node) + node tile (status, agent, error, output
  tail). Read-only; pembatalan tetap di Mission Control.

## 5. SDK publik (`packages/tiko_sdk`)

- `TikoStream` multi-listener: broadcast + replay hingga 1000 event
  terakhir per listener (tidak lagi "Stream has already been listened to").
- Resource baru: `TikoVoice.ttsProviders()` / `TikoVoice.tts(...)`,
  `TikoMcp.config()` / `upsert()` / `delete()` / `registrySearch()` /
  `registryPreview()`, `TikoTeams.swarmSnapshot()`.
- Test: `tiko_sdk_stream_multi_test.dart` (dua listener + replay listener
  telat) dan perluasan `tiko_sdk_providers_test.dart`.

## 6. Status

| Item | Status |
|---|---|
| Bedrock Converse streaming + decoder eventstream + test | Implemented |
| Tool `tts_speak` + endpoint `/v1/voice/tts*` + wiring agentd | Implemented (fail-closed, voice off → tidak terekspos) |
| Bug factory TTS `deepinfra` | Fixed |
| MCP marketplace (endpoint + GUI + SDK) | Implemented (instalasi tetap via `POST /v1/mcp/config`) |
| Swarm board GUI | Implemented (read-only) |
| SDK multi-listener + resource voice/mcp/swarm | Implemented |

Belum dalam batch ini (defer, lihat gap analysis): streaming Bedrock untuk
`invoke` bidirectional, allowlist jaringan per-tool, A2A streaming
fine-grained, remote cloud agent.
