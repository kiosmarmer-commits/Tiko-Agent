# 133 — Scheduler DLQ GUI

**Status:** Implemented (Flutter source); Flutter analyze/test/build and device QA pending

**Relasi dokumen:** [128-SCHEDULER-DLQ-2026-12.md](128-SCHEDULER-DLQ-2026-12.md)
(API dan semantik delivery), [63-STATUS-GAP.md](63-STATUS-GAP.md) (status hidup).

## 1. Masalah

Endpoint dead-letter queue scheduler sudah tersedia di backend, tetapi operator
Flutter hanya melihat daftar cron job. Output yang gagal dikirim permanen tidak
bisa diperiksa, dikirim ulang, atau dibuang dari GUI.

## 2. Implementasi

- `AgentApiClient` menambahkan `listDeadLetters`, `replayDeadLetter`, dan
  `discardDeadLetter` dengan timeout dan error typed yang sama dengan client
  jobs lainnya.
- `HttpAgentRepository.jobs()` menggabungkan daftar job dan DLQ dalam
  `JobsSnapshot`. Daemon lama yang menjawab `501 not_implemented` tetap
  menghasilkan snapshot job dengan DLQ kosong; error lain diteruskan agar tidak
  disembunyikan.
- `DeadLetterInfo` memetakan `job_id`, `run_id`, `text`, `at`, `error`,
  `channel`, dan `prompt` ke model typed.
- Halaman **Automations** menambahkan bagian dead-letter queue. Setiap kartu
  menampilkan identitas job/run, channel, waktu, error, dan output. Replay dan
  discard memerlukan konfirmasi, memiliki busy state, memuat ulang snapshot,
  dan menampilkan snackbar hasil atau aksi retry pada kegagalan.
- `app_state.dart` menghubungkan callback ke repository dan refresh admin yang
  sudah ada. String GUI tersedia dalam ARB `id` dan `en` beserta deklarasi
  lokalisasi yang digunakan source.

## 3. API yang dipakai

| Endpoint | Kegunaan |
|---|---|
| `GET /v1/jobs/dead-letters` | daftar entri DLQ |
| `POST /v1/jobs/<id>/dead-letter/replay` | antrekan ulang output |
| `POST /v1/jobs/<id>/dead-letter/discard` | buang output secara permanen |

Backend mengembalikan `404` untuk job/entri yang tidak ada dan `409` untuk
replay yang bertabrakan dengan delivery pending. GUI tidak mengubah semantik
tersebut menjadi keberhasilan palsu.

## 4. Batas dan keamanan

Replay memakai runId/idempotency key yang sama. Delivery tetap
**at-least-once**; duplikasi masih mungkin tanpa sink transaksional yang
mendukung dedup. Exactly-once end-to-end tidak diklaim. Discard adalah tindakan
irreversible dan selalu meminta konfirmasi. GUI hanya menampilkan payload yang
dikembalikan daemon; ia tidak menambahkan kredensial atau payload provider ke
log, state persistent, atau URL.

## 5. Test dan verifikasi

- Backend: `packages/agent_scheduler/test/dead_letter_test.dart`,
  `packages/agent_gateway/test/http_api_dead_letters_test.dart`, dan
  `packages/agent_gateway/test/http_api_jobs_test.dart` — 19 test lulus pada
  branch ini.
- Flutter: `apps/agent_flutter/test/automations_repository_test.dart` menambah
  parsing typed, aksi replay/discard, dan fallback daemon lama;
  `apps/agent_flutter/test/dead_letters_view_test.dart` menambah state kosong,
  konfirmasi replay/discard, callback, dan refresh.
- Flutter SDK tidak tersedia di sandbox, sehingga `flutter analyze`,
  `flutter test`, build, dan QA perangkat belum dijalankan lokal. Status tetap
  source-implemented sampai pemeriksaan host/CI selesai.
