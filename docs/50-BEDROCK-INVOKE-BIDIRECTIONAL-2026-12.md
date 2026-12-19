# 50 — Bedrock `invoke` Bidirectional Streaming (Desember 2026)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## Latar belakang

Item terakhir yang ditunda di docs/46: selain `converse`/`converse-stream`,
Bedrock Runtime memiliki dua API lagi — `invoke-with-response-stream`
(payload native per model family, bukan Converse) dan
`invoke-with-bidirectional-stream` (WebSocket dua arah, dipakai model
percakapan real-time seperti Nova Sonic). Batch 5 menambahkan keduanya.

## 1. Encoder eventstream publik (`bedrock_eventstream.dart`)

`encodeBedrockEventStreamFrame({headers, payload})` — kebalikan decoder yang
sudah ada, struktur frame identik: prelude (total_len + headers_len +
prelude_crc atas 8 byte pertama) + headers + payload JSON + message CRC32.
Tipe header didukung: bool (0/1), int (4, Int32 BE), string (7, len u16 BE).
Dipakai untuk membangun frame klien bidirectional dan sebagai orkestrator
frame test (round-trip diverifikasi decoder).

## 2. `invoke-with-response-stream` (`BedrockProvider.invokeStream`)

- `invokeStreamUri` → `https://<host>/model/<id>/invoke-with-response-stream`.
- `invokeStream(invokeBody)` — pola kirim sama dengan `_chatStream`
  (SigV4 header, timeout, close bila client buatan sendiri).
- Konsumsi (`_consumeInvokeStream`):
  - `:message-type: exception` → `LlmError` (fail-closed).
  - `:event-type: chunk` → payload `{"bytes": "<base64>"}` di-decode base64 +
    UTF-8 + JSON, teks diekstrak per bentuk model family:
    - `completion` (Claude/Llama via Invoke),
    - `delta.text` (Titan Text),
    - `outputs[i].text` (Titan lama),
    - `output.text` (Nova).
  - Usage dari `amazon-bedrock-invocationMetrics`
    (`inputTokenCount`/`outputTokenCount`) → `LlmUsage`.
  - API ini tidak punya frame stop eksplisit — selesai saat socket tutup,
    diakhiri `LlmDone(finishReason: 'stop')` (didokumentasikan jujur).

## 3. `invoke-with-bidirectional-stream` (`bedrock_bidirectional.dart`)

- `BedrockSocket` (abstraksi: `bytes`/`send`/`close`) + `IoBedrockSocket`
  di atas `dart:io` WebSocket — socket dapat diinjeksi untuk uji loopback.
- `buildBidirectionalUri(...)` — `wss://<host>/model/<id>/invoke-with-
  bidirectional-stream` + query SigV4 **presigned** (`awsSigV4PresignedQuery`:
  `X-Amz-Algorithm/Credential/Date/Expires/SignedHeaders=host/SecurityToken/
  Signature`; canonical request GET, hanya header `host`, payload sha256
  string kosong). Koneksi WS tidak bisa membawa header `Authorization`,
  jadi kredensial di-presign ke query — `amzDate` eksplisit agar uji
  deterministik.
- `BedrockBidirectionalSession`:
  - `send({eventType, payload})` — frame di-encode dengan header
    `:message-type: event` + `:event-type: <tipe>`.
  - `events` — decode `decodeBedrockEventStream(socket.bytes)`; frame CRC
    korup atau `exception` → event `isError` lalu sesi ditutup (fail-closed).
  - `connect()`/`close()`; `send` sebelum connect / setelah close →
    `StateError`.

## 4. Test

`packages/agent_providers/test/bedrock_invoke_test.dart` (round-trip encoder
semua tipe header, invoke chunk semua bentuk model family + metrics,
exception, payload korup, struktur presigned deterministik) dan
`bedrock_bidirectional_test.dart` (echo server loopback 127.0.0.1 + CRC
korup fail-closed + exception menutup sesi). Semua offline — tanpa
kredensial nyata, tanpa jaringan eksternal.

## Status

**Implemented** — kode, ekspor publik (`agent_providers.dart`), dan test
kontrak tersedia. Kredensial nyata tidak diperlukan untuk test.
