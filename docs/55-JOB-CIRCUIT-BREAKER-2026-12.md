# docs/55 — Circuit Breaker Job Scheduler (Auto-Pause Streak Gagal)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Tanggal: 2026-12
Status: Implemented (opt-in, default off)
Scope: `packages/agent_scheduler` (Scheduler, JobStore), `packages/tiko_runtime` (config + event)

## Latar belakang

Kontrak scheduler adalah **at-least-once**: job yang gagal run di-`releaseRun`
dan diklaim ulang tick berikutnya (tiap 20 detik), tanpa batas. Untuk job yang
gagal permanen (prompt selalu error, LLM down lama, bot/team yang dibutuhkan
hilang), ini berarti:

- retry tiap 20 detik tanpa henti (banjir event `job.failed` + `job.retry`);
- pemborosan token LLM pada setiap tick;
- `failureStreak` dicatat (`JobStore.recordFailure`) tetapi tidak pernah dipakai.

Kontras: delivery output **sudah** punya circuit breaker (`maxDeliveryAttempts`
= 5 + backoff 20s→1m→5m→15m→1h → `failDeliveryPermanently`).

## Desain

Prinsip: **additive, default off, fail-closed, jujur**.

- Knob konfigurasi baru: `agent.job_max_failure_streak` (integer ≥ 0,
  **default 0 = off** — perilaku retry tanpa batas tidak berubah).
- Setelah `onJob` gagal dan `releaseRun`, bila cap > 0 dan
  `job.failureStreak >= cap` → job di-`pause` otomatis
  (`JobStore.update(id, paused: true)`):
  - `_claim` melewatkan job paused → **tidak diklaim lagi** tick berikutnya;
  - run yang in-flight tetap at-least-once (tidak ada perubahan kontrak);
  - `lastError` terakhir tetap tersimpan (`[CRON_FAILURE] ...`).
- Event bus baru: `job.auto_paused` (bebas-konten, lewat sanitizer) berisi
  `job_id`, `failure_streak`, `error` terakhir, dan `hint` resume manual.
- **Resume manual mereset streak**: `update_job paused=false` maupun
  `setPaused(id, false)` mengembalikan `failureStreak = 0` agar circuit
  breaker tidak langsung mem-pause ulang pada satu run berikutnya. Sukses run
  (`recordSuccess`) juga selalu mereset streak (kontrak lama).

Kapan pause dipicu: streak dihitung **setelah** `recordFailure` pada run yang
gagal (runner mencatat sebelum rethrow), sehingga cap = N berarti tepat N
kegagalan berturut-turut memicu pause pada kegagalan ke-N.

## Wiring

- `Scheduler({int maxJobFailureStreak = 0, void Function(Job, int, Object)?
  onJobAutoPaused})` — jalur pause ada di catch `_runTick` setelah
  `releaseRun`, sebelum `onError`.
- `TikoConfig.jobMaxFailureStreak` ← `agent.job_max_failure_streak`
  (nilai invalid → `ConfigIssue`, fail-closed).
- `TikoRuntime.startScheduler` meneruskan cap + callback;
  `_SchedulerJobRunner.onJobAutoPaused` menerbitkan event `job.auto_paused`.

## Kebijakan status (jujur)

- Off (`0`): retry tanpa batas seperti sebelumnya — untuk host yang memantau
  event dan menangani sendiri.
- On (≥ 1): job gagal permanen berhenti memboros token; pemulihan selalu
  manual (operator resume) — tidak ada auto-resume, tidak ada klaim
  "self-healing".

## Test

- `packages/agent_scheduler/test/scheduler_circuit_breaker_test.dart`:
  1. cap 2 → dua kegagalan → paused, event terbit, tick berikutnya kosong;
  2. default 0 → empat kegagalan → tetap diklaim ulang (perilaku lama);
  3. sukses mereset streak; resume manual (`update`/`setPaused`) mereset.
