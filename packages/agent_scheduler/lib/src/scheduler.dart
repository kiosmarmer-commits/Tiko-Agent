import 'dart:async';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

import 'job_store.dart';

typedef JobHandler = Future<void> Function(InboundMessage message, Job job);

/// Kunci idempotensi deterministik untuk satu delivery output job: pasangan
/// (jobId, runId) stabil lintas retry dan crash, sehingga sink/gateway yang
/// mendukung dedup (Matrix txnId, SMTP Message-ID) dapat mengenali kirim
/// ulang dari pengiriman baru. Kirim ulang run yang sama menghasilkan kunci
/// yang sama; run berbeda dari job yang sama menghasilkan kunci berbeda.
String deliveryIdempotencyKey(String jobId, String runId) =>
    'tik-${jobId}_$runId';

/// Mengirim satu output job yang diantre ke channel tujuannya. Melempar
/// (atau melewati batas delivery timeout) berarti gateway menolak atau
/// tidak pernah meng-ack pesan; scheduler me-retry dengan backoff.
typedef DeliveryHandler = Future<void> Function(
  Job job,
  String runId,
  String sessionKey,
  String text,
);

/// Kebijakan untuk delivery yang tertangkap di tengah pengiriman saat
/// proses daemon mati (pesan platform **mungkin** sudah terkirim):
///
/// - [resend] (default, at-least-once): kirim ulang di tick berikutnya.
///   Penerima bisa melihat pesan duplikat, tapi output tidak pernah hilang.
/// - [review]: JANGAN kirim ulang otomatis — tandai gagal permanen dengan
///   penjelasan agar operator meninjau dan memutuskan (mencegah duplikat,
///   dengan risiko output hilang bila tidak ditinjau).
enum DeliveryDuplicatePolicy { resend, review }

/// Tick-loop scheduler (TASK-05-03). Source of truth = JobStore.
///
/// Tanpa [deliver] kontrak tidak berubah: run selesai begitu giliran agent
/// sukses. Dengan [deliver], runtime mengantre output lewat
/// [JobStore.awaitDelivery] setelah giliran sukses, dan run hanya di-ack
/// setelah sink mengonfirmasi delivery. Kegagalan delivery di-retry dengan
/// backoff sampai [maxDeliveryAttempts]; setelah itu delivery ditandai
/// gagal permanen dan giliran agent tidak pernah di-replay.
class Scheduler {
  Scheduler({
    required this.store,
    required this.onJob,
    this.tickInterval = const Duration(seconds: 20),
    this.onError,
    this.deliver,
    this.maxDeliveryAttempts = 5,
    this.deliveryBackoff = const [
      Duration(seconds: 20),
      Duration(minutes: 1),
      Duration(minutes: 5),
      Duration(minutes: 15),
      Duration(hours: 1),
    ],
    this.deliveryTimeout = const Duration(seconds: 30),
    this.duplicatePolicy = DeliveryDuplicatePolicy.resend,
    this.onDelivered,
    this.onDeliveryRetry,
    this.onDeliveryFailed,
    this.maxJobFailureStreak = 0,
    this.onJobAutoPaused,
  });

  final JobStore store;
  final JobHandler onJob;
  final Duration tickInterval;
  final void Function(Job job, Object error)? onError;

  /// Sink delivery outbound; null mempertahankan kontrak ack lama.
  final DeliveryHandler? deliver;
  final int maxDeliveryAttempts;
  final List<Duration> deliveryBackoff;
  final Duration deliveryTimeout;

  /// Kebijakan delivery in-flight yang dipulihkan saat startup (lihat
  /// [DeliveryDuplicatePolicy]).
  final DeliveryDuplicatePolicy duplicatePolicy;
  final void Function(Job job, String runId, int attempts)? onDelivered;
  final void Function(Job job, String runId, int attempt, Object error)?
      onDeliveryRetry;
  final void Function(Job job, String runId, int attempts, Object error)?
      onDeliveryFailed;

  /// Circuit breaker (docs/55): bila > 0, job yang gagal run berturut-turut
  /// mencapai [maxJobFailureStreak] di-pause otomatis (tidak diklaim lagi
  /// tick berikutnya) sampai resume manual — mencegah retry tiap tick (20s)
  /// tanpa henti untuk job yang gagal permanen. 0 (default) = off —
  /// perilaku at-least-once tanpa batas seperti sebelumnya.
  final int maxJobFailureStreak;

  /// Dipanggil tepat setelah job di-pause otomatis oleh circuit breaker;
  /// [streak] = jumlah kegagalan berturut-turut saat pause dipicu.
  final void Function(Job job, int streak, Object error)? onJobAutoPaused;

  Timer? _timer;
  final _runningIds = <String>{};
  final _runIds = <String>{};
  bool _tickInFlight = false;
  bool _stopped = false;
  Future<void>? _activeTick;
  Future<void> _startupRecovery = Future<void>.value();
  bool _recoveryStarted = false;

  Future<void> _ensureStartupRecovery() {
    if (!_recoveryStarted) {
      _recoveryStarted = true;
      _startupRecovery = _recoverInFlightDeliveries();
    }
    return _startupRecovery;
  }

  void start() {
    if (_timer != null) return;
    _stopped = false;
    _ensureStartupRecovery();
    _timer = Timer.periodic(tickInterval, (_) {
      unawaited(tick().catchError((Object _) {
        // Timer callback must not leak an unhandled asynchronous error.
      }));
    });
    unawaited(tick().catchError((Object _) {}));
  }

  void stop() {
    _stopped = true;
    _timer?.cancel();
    _timer = null;
  }

  /// Pulihkan delivery yang tertangkap di tengah pengiriman saat proses
  /// sebelumnya mati. Policy `resend` membiarkannya jatuh tempo lagi
  /// (perilaku at-least-once); policy `review` menandainya gagal permanen
  /// dengan penjelasan — tanpa kirim ulang otomatis.
  Future<void> _recoverInFlightDeliveries() async {
    if (duplicatePolicy != DeliveryDuplicatePolicy.review) return;
    for (final job in store.inFlightDeliveries()) {
      final runId = job.deliveryRunId!;
      try {
        await store.failDeliveryPermanently(
          job.id,
          runId,
          'delivery mungkin sudah terkirim sebelum daemon mati '
              '(jendela at-least-once); duplicate_policy=review — '
              'tinjau manual sebelum kirim ulang',
        );
      } catch (e) {
        stderr.writeln('scheduler: audit event pemulihan gagal: $e');
        rethrow; // fail-closed: jangan mulai tick bila DLQ belum durable
      }
      try {
        onDeliveryFailed?.call(
          job,
          runId,
          job.deliveryAttempts,
          StateError('delivery in-flight dipulihkan dengan policy review'),
        );
      } catch (e) {
        stderr.writeln('scheduler: audit event review gagal: $e');
      }
    }
  }

  Future<void> tick() {
    if (_stopped || _tickInFlight) return Future<void>.value();
    _tickInFlight = true;
    final work = _runTickAfterRecovery();
    _activeTick = work;
    return work.whenComplete(() {
      if (identical(_activeTick, work)) _activeTick = null;
      _tickInFlight = false;
    });
  }

  Future<void> shutdown({Duration timeout = const Duration(seconds: 30)}) async {
    stop();
    final active = _activeTick;
    if (active == null) return;
    try {
      await active.timeout(timeout);
    } on TimeoutException {
      // Runtime shutdown remains bounded; durable pending_run_at and the
      // queued delivery are replayed by the next daemon.
    }
  }

  Future<void> _runTickAfterRecovery() async {
    await _ensureStartupRecovery();
    if (_stopped) return;
    await _runTick();
  }

  Future<void> _runTick() async {
    final due = await store.claimDuePersisted(DateTime.now().toUtc());
    for (final job in due) {
      if (_stopped) break;
      if (!_runningIds.add(job.id)) continue;
      if (store.deliveryPending(job.id)) {
        // Output sudah digenerate di tick sebelumnya; loop delivery di bawah
        // yang memegang run ini sampai gateway meng-ack.
        _runningIds.remove(job.id);
        continue;
      }
      final scheduled = job.scheduledAt ?? job.pendingRunAt ?? job.nextRun;
      final runId = '${job.id}@${scheduled.toUtc().toIso8601String()}';
      if (_runIds.contains(runId)) {
        _runningIds.remove(job.id);
        continue;
      }
      try {
        final msg = InboundMessage(
          channel: 'scheduler',
          userKey: job.userKey,
          sessionKey: _sessionKey(job),
          text: job.prompt,
          meta: {
            'job_id': job.id,
            'run_id': runId,
            'scheduled_at': scheduled.toUtc().toIso8601String(),
            'target_channel': job.channel,
          },
        );
        await onJob(msg, job);
        if (!store.deliveryPending(job.id)) {
          await store.completeRun(job.id, scheduled);
          _runIds.add(runId);
        }
        // else: runtime sudah mengantre output secara durabel; loop delivery
        // di bawah menuntaskan run saat gateway meng-ack.
      } catch (error) {
        try {
          await store.releaseRun(job.id);
        } catch (e) {
          stderr.writeln('scheduler: releaseRun gagal: $e');
        }
        // Circuit breaker (docs/55): capai cap streak gagal → pause otomatis
        // agar tick berikutnya tidak mengklaim ulang job yang gagal permanen.
        // Resume manual mereset streak (JobStore.update/setPaused).
        if (maxJobFailureStreak > 0 && job.failureStreak >= maxJobFailureStreak) {
          try {
            store.update(job.id, paused: true);
          } catch (e) {
            stderr.writeln('scheduler: auto-pause gagal: $e');
          }
          try {
            onJobAutoPaused?.call(job, job.failureStreak, error);
          } catch (_) {} // best-effort
        }
        try { onError?.call(job, error); } catch (_) {} // best-effort
      } finally {
        _runningIds.remove(job.id);
      }
    }
    await _runDeliveries();
    if (_runIds.length > 500) {
      final recent = _runIds.toList();
      _runIds
        ..clear()
        ..addAll(recent.sublist(recent.length - 200));
    }
  }

  String _sessionKey(Job job) =>
      '${job.channel}:${job.userKey}:job:${job.id}';

  Future<void> _runDeliveries() async {
    final sink = deliver;
    if (sink == null) return;
    final due = await store.claimDueDeliveries(DateTime.now().toUtc());
    for (final job in due) {
      if (_stopped) break;
      if (!_runningIds.add('delivery:${job.id}')) continue;
      final runId = job.deliveryRunId!;
      final text = job.deliveryText ?? '';
      final attempt = job.deliveryAttempts;
      try {
        await sink(job, runId, _sessionKey(job), text).timeout(deliveryTimeout);
        await store.completeDelivery(job.id, runId);
        try { onDelivered?.call(job, runId, attempt); } catch (_) {} // best-effort
      } catch (error) {
        if (attempt >= maxDeliveryAttempts) {
          try {
            await store.failDeliveryPermanently(job.id, runId, '$error');
          } catch (e) {
            stderr.writeln('scheduler: failDeliveryPermanently gagal: $e');
          }
          try {
            onDeliveryFailed?.call(job, runId, attempt, error);
          } catch (_) {} // best-effort
        } else {
          final delay =
              deliveryBackoff[attempt.clamp(1, deliveryBackoff.length) - 1];
          try {
            await store.scheduleDeliveryRetry(
              job.id,
              runId,
              delay,
              error: '$error',
            );
          } catch (e) {
            stderr.writeln('scheduler: persist jadwal retry gagal: $e');
          }
          try {
            onDeliveryRetry?.call(job, runId, attempt, error);
          } catch (_) {} // best-effort
        }
      } finally {
        _runningIds.remove('delivery:${job.id}');
      }
    }
  }
}
