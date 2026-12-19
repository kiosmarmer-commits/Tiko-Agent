# 128 — Dead-letter queue (DLQ) scheduler

**Status:** Implemented (Dart) — audit 2026-12-19 working tree
**Relasi dokumen:** [05-SCHEDULER-BOT-GATEWAY.md](05-SCHEDULER-BOT-GATEWAY.md)
(delivery at-least-once), [63-STATUS-GAP.md](63-STATUS-GAP.md) (status hidup).

## 1. Masalah yang diselesaikan

Sebelumnya delivery yang gagal permanen (retry habis atau
`duplicate_policy=review` setelah crash) hanya meninggalkan `delivery_state:
failed` + error — **payload output dihapus** oleh
`JobStore.failDeliveryPermanently`, sehingga operator tidak bisa menginspeksi
atau mengirim ulang output yang hilang. Tidak ada dead-letter queue.

## 2. Perilaku

Saat delivery gagal permanen, payload output dipindah (bukan dihapus) ke field
DLQ durabel pada job:

| Field JSON | Arti |
|---|---|
| `dead_letter_run_id` | runId delivery gagal (dipertahankan) |
| `dead_letter_text` | payload output asli |
| `dead_letter_at` | kapan output mendarat di DLQ |
| `dead_letter_error` | error terakhir (disanitasi, cap 500 char) |

Run terjadwal dituntaskan seperti sebelumnya (giliran agent tidak di-replay —
itu sudah sukses); hanya **delivery output** yang menunggu tindakan operator.

### Endpoint API (docs/128)

| Endpoint | Fungsi |
|---|---|
| `GET /v1/jobs/dead-letters` | daftar DLQ: `job_id`, `run_id`, `text`, `at`, `error`, `channel`, `prompt` |
| `POST /v1/jobs/<id>/dead-letter/replay` | antrekan ulang output ke delivery loop |
| `POST /v1/jobs/<id>/dead-letter/discard` | buang output (irreversible, keputusan operator) |

Callback gateway yang null → `501 not_implemented` (fail-closed). `agentd`
menerjemahkan StateError store: job asing/tanpa DLQ → `404`, replay saat ada
delivery pending lain → `409`. Field `dead_letter_run_id` juga disertakan pada
`GET /v1/jobs` untuk visibilitas GUI.

### Replay dan exactly-once

`replayDeadLetter` mengantrekan ulang dengan **runId yang SAMA**, sehingga
`deliveryIdempotencyKey(jobId, runId)` tetap stabil lintas replay. Sink yang
mendukung dedup (Matrix `txnId`, SMTP `Message-ID`) dapat menolak duplikat.

**Exactly-once end-to-end TIDAK diklaim.** Tanpa sink transaksional, jendela
duplikasi at-least-once tetap ada (pesan platform mungkin sudah terkirim saat
daemon mati). DLQ mengubah "output hilang" menjadi "output menunggu keputusan
operator" — itu batas yang didukung source.

## 3. Entry point source

- `packages/agent_scheduler/lib/src/job_store.dart` — field DLQ pada `Job`
  (dengan validasi `fromJson` fail-closed), `deadLetters()`,
  `replayDeadLetter()`, `discardDeadLetter()`; `failDeliveryPermanently`
  memindahkan payload ke DLQ.
- `packages/agent_gateway/lib/src/http_api.dart` — tiga endpoint di atas.
- `apps/agentd/bin/agentd.dart` — wiring callback ke `rt.jobs` + terjemahan
  error 404/409.

## 4. Test

- `packages/agent_scheduler/test/dead_letter_test.dart` — retry habis → DLQ
  berisi payload+runId asli; replay memakai runId sama dan idempotency key
  stabil; replay/discard fail-closed (job asing, tanpa DLQ, delivery pending);
  DLQ tahan restart dan field rusak ditolak saat load; sink sukses setelah
  replay menerima output.
- `packages/agent_gateway/test/http_api_dead_letters_test.dart` — 501 tanpa
  callback, list/replay/discard, validasi id 400, terjemahan 404/409.
- Regresi: `packages/agent_scheduler/test/delivery_ack_test.dart`,
  `duplicate_policy_test.dart`.
