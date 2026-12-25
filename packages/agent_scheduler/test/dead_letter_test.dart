// docs/128 — dead-letter queue scheduler: payload output yang gagal dikirim
// permanen dipertahankan durabel (tidak dihapus), bisa diinspeksi, di-replay
// dengan runId/idempotency key yang SAMA, atau di-discard oleh operator.
// Exactly-once end-to-end TIDAK diklaim: tanpa sink transaksional jendela
// duplikasi at-least-once tetap ada; dedup hanya di sink yang mendukung.
import 'dart:async';
import 'dart:io';

import 'package:agent_scheduler/agent_scheduler.dart';
import 'package:test/test.dart';


class _DelayedSaveStore extends JobStore {
  bool delayNextSave = false;
  final saveStarted = Completer<void>();
  final releaseSave = Completer<void>();

  @override
  Future<void> save() async {
    if (delayNextSave) {
      delayNextSave = false;
      if (!saveStarted.isCompleted) saveStarted.complete();
      await releaseSave.future;
    }
    await super.save();
  }
}

void main() {
  Job forceDue(JobStore store) {
    final job = store.add(
      cron: '* * * * *',
      prompt: 'ping',
      channel: 'cli',
      userKey: 'u',
    );
    job.nextRun = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    return job;
  }

  /// Scheduler dengan sink selalu gagal: output mendarat di DLQ dengan
  /// payload + runId asli tetap utuh setelah retry habis.
  test('retry habis → dead letter menyimpan payload + runId asli', () async {
    final store = JobStore();
    final job = forceDue(store);
    final scheduler = Scheduler(
      store: store,
      onJob: (message, job) async => store.awaitDelivery(
        job.id,
        message.meta['run_id'] as String,
        'output penting',
      ),
      deliver: (job, runId, sessionKey, text) async =>
          throw StateError('gateway down'),
      maxDeliveryAttempts: 2,
      deliveryBackoff: const [Duration.zero, Duration.zero],
    );
    for (var i = 0; i < 5 && store.deadLetters().isEmpty; i++) {
      await scheduler.tick();
    }
    final dead = store.deadLetters();
    expect(dead, hasLength(1));
    expect(dead.single.id, job.id);
    expect(dead.single.deadLetterText, 'output penting');
    expect(dead.single.deadLetterRunId, isNotNull);
    expect(dead.single.deadLetterError, contains('gateway down'));
    expect(dead.single.deadLetterAt, isNotNull);
    expect(dead.single.deliveryState, 'failed');
    expect(dead.single.deliveryRunId, isNull);
    expect(dead.single.pendingRunAt, isNull); // run dituntaskan, tidak di-replay
    // Dead letter tidak ikut diklaim sebagai delivery pending.
    expect(await store.claimDueDeliveries(DateTime.now().toUtc()), isEmpty);
  });

  test('replayDeadLetter antre ulang dengan runId sama; ack menghapus DLQ',
      () async {
    final store = JobStore();
    final job = forceDue(store);
    final scheduler = Scheduler(
      store: store,
      onJob: (message, job) async => store.awaitDelivery(
        job.id,
        message.meta['run_id'] as String,
        'output penting',
      ),
      deliver: (job, runId, sessionKey, text) async =>
          throw StateError('gateway down'),
      maxDeliveryAttempts: 1,
      deliveryBackoff: const [Duration.zero],
    );
    for (var i = 0; i < 5 && store.deadLetters().isEmpty; i++) {
      await scheduler.tick();
    }
    final runId = store.deadLetters().single.deadLetterRunId!;
    final keyBefore = deliveryIdempotencyKey(job.id, runId);

    await store.replayDeadLetter(job.id);
    expect(store.deadLetters(), isEmpty);
    expect(store.deliveryPending(job.id), isTrue);
    final claimed = await store.claimDueDeliveries(DateTime.now().toUtc());
    expect(claimed, hasLength(1));
    expect(claimed.single.deliveryRunId, runId);
    expect(claimed.single.deliveryText, 'output penting');
    expect(claimed.single.deliveryAttempts, 1);
    // Idempotency key stabil lintas replay — sink dengan dedup menolak duplikat.
    expect(deliveryIdempotencyKey(job.id, claimed.single.deliveryRunId!),
        keyBefore);
    await store.completeDelivery(job.id, runId);
    expect(store.deadLetters(), isEmpty);
    expect(store.deliveryPending(job.id), isFalse);
  });

  test('replay/discard fail-closed: job asing, tanpa DLQ, delivery pending',
      () async {
    final store = JobStore();
    final job = forceDue(store);
    await expectLater(() => store.replayDeadLetter('asing'), throwsStateError);
    await expectLater(() => store.replayDeadLetter(job.id), throwsStateError);
    await expectLater(() => store.discardDeadLetter(job.id), throwsStateError);

    // Buat dead letter manual lewat alur permanen.
    await store.claimDuePersisted(DateTime.now().toUtc());
    await store.awaitDelivery(job.id, 'run-dlq', 'payload');
    await store.failDeliveryPermanently(job.id, 'run-dlq', 'gagal');
    expect(store.deadLetters(), hasLength(1));

    // Dead letter baru + delivery pending lain → replay ditolak 409-ish.
    job.nextRun = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    await store.claimDuePersisted(DateTime.now().toUtc());
    await store.awaitDelivery(job.id, 'run-baru', 'output baru');
    await expectLater(
        () => store.replayDeadLetter(job.id), throwsStateError);

    await store.discardDeadLetter(job.id);
    expect(store.deadLetters(), isEmpty);
    await expectLater(
        () => store.discardDeadLetter(job.id), throwsStateError);
    // Delivery pending baru tetap utuh dan bisa di-ack.
    await store.completeDelivery(job.id, 'run-baru');
    expect(store.deliveryPending(job.id), isFalse);
  });

  test('dead letter tahan restart; field rusak ditolak saat load', () async {
    final dir = await Directory.systemTemp.createTemp('tiko_dlq_');
    try {
      final path = '${dir.path}/jobs.json';
      final store = JobStore(persistPath: path);
      await store.load();
      final job = forceDue(store);
      await store.save();
      await store.claimDuePersisted(DateTime.now().toUtc());
      await store.awaitDelivery(job.id, 'run-dlq', 'payload durabel');
      await store.failDeliveryPermanently(job.id, 'run-dlq', 'gagal permanen');

      final reloaded = JobStore(persistPath: path);
      await reloaded.load();
      expect(reloaded.loadError, isNull);
      final dead = reloaded.deadLetters();
      expect(dead, hasLength(1));
      expect(dead.single.deadLetterText, 'payload durabel');
      expect(dead.single.deadLetterRunId, 'run-dlq');
      await reloaded.replayDeadLetter(job.id);
      expect(reloaded.deliveryPending(job.id), isTrue);

      // Field DLQ rusak → entry ditolak, file tidak ditimpa diam-diam.
      final brokenPath = '${dir.path}/jobs_broken.json';
      final brokenStore = JobStore(persistPath: brokenPath);
      await brokenStore.load();
      final job2 = forceDue(brokenStore);
      await brokenStore.save();
      await brokenStore.claimDuePersisted(DateTime.now().toUtc());
      await brokenStore.awaitDelivery(job2.id, 'run-dlq', 'payload durabel');
      await brokenStore.failDeliveryPermanently(
          job2.id, 'run-dlq', 'gagal permanen');
      final file = File(brokenPath);
      final entries = (await file.readAsString()).replaceAll(
          '"dead_letter_text": "payload durabel"', '"dead_letter_text": 42');
      expect(entries, contains('"dead_letter_text": 42'));
      await file.writeAsString(entries);
      final broken = JobStore(persistPath: brokenPath);
      await broken.load();
      expect(broken.loadError, contains('dead_letter_text'));
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test('scheduler deliver sukses setelah replay: output sampai ke sink', () async {
    final store = JobStore();
    final job = forceDue(store);
    var failSink = true;
    final delivered = <String>[];
    final scheduler = Scheduler(
      store: store,
      onJob: (message, job) async => store.awaitDelivery(
        job.id,
        message.meta['run_id'] as String,
        'output penting',
      ),
      deliver: (job, runId, sessionKey, text) async {
        if (failSink) throw StateError('gateway down');
        delivered.add('$runId|$text');
      },
      maxDeliveryAttempts: 1,
      deliveryBackoff: const [Duration.zero],
    );
    for (var i = 0; i < 5 && store.deadLetters().isEmpty; i++) {
      await scheduler.tick();
    }
    expect(store.deadLetters(), hasLength(1));
    final runId = store.deadLetters().single.deadLetterRunId!;

    failSink = false;
    await store.replayDeadLetter(job.id);
    await scheduler.tick();
    expect(delivered, ['$runId|output penting']);
    expect(store.deadLetters(), isEmpty);
    expect(store.get(job.id)!.deliveryState, 'delivered');
  });

  test('start menunggu DLQ durable sebelum tick memproses job lain', () async {

    final store = _DelayedSaveStore();
    final recoveryJob = store.add(
      cron: '* * * * *',
      prompt: 'delivery sedang in-flight',
      channel: 'cli',
      userKey: 'u',
    );
    recoveryJob.nextRun = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    await store.claimDuePersisted(DateTime.now().toUtc());
    await store.awaitDelivery(recoveryJob.id, 'run-inflight', 'payload sensitif');
    recoveryJob
      ..deliveryAttempts = 1
      ..deliveryNextAt = null;

    final nextJob = store.add(
      cron: '* * * * *',
      prompt: 'job berikutnya',
      channel: 'cli',
      userKey: 'u',
    );
    nextJob.nextRun = DateTime.now().toUtc().subtract(const Duration(minutes: 1));

    final handled = <String>[];
    final jobHandled = Completer<void>();
    final delivered = <String>[];
    final scheduler = Scheduler(
      store: store,
      onJob: (message, job) async {
        handled.add(job.id);
        if (!jobHandled.isCompleted) jobHandled.complete();
      },
      deliver: (job, runId, sessionKey, text) async {
        delivered.add(runId);
      },
      duplicatePolicy: DeliveryDuplicatePolicy.review,
    );
    store.delayNextSave = true;

    scheduler.start();
    await store.saveStarted.future.timeout(const Duration(seconds: 1));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(handled, isEmpty,
        reason: 'tick pertama harus menunggu state DLQ selesai ditulis');
    expect(delivered, isEmpty);

    store.releaseSave.complete();
    await jobHandled.future.timeout(const Duration(seconds: 1));
    await scheduler.shutdown(timeout: const Duration(seconds: 2));

    expect(store.deadLetters(), hasLength(1));
    expect(store.deadLetters().single.deadLetterRunId, 'run-inflight');
    expect(handled, contains(nextJob.id));
    expect(delivered, isEmpty);
  });

  test('tick langsung tanpa start juga menunggu DLQ durable', () async {

    final store = _DelayedSaveStore();
    final recoveryJob = store.add(
      cron: '* * * * *',
      prompt: 'delivery sedang in-flight',
      channel: 'cli',
      userKey: 'u',
    );
    recoveryJob.nextRun = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    await store.claimDuePersisted(DateTime.now().toUtc());
    await store.awaitDelivery(recoveryJob.id, 'run-inflight', 'payload sensitif');
    recoveryJob
      ..deliveryAttempts = 1
      ..deliveryNextAt = null;

    final nextJob = store.add(
      cron: '* * * * *',
      prompt: 'job berikutnya',
      channel: 'cli',
      userKey: 'u',
    );
    nextJob.nextRun = DateTime.now().toUtc().subtract(const Duration(minutes: 1));

    final handled = <String>[];
    final jobHandled = Completer<void>();
    final delivered = <String>[];
    final scheduler = Scheduler(
      store: store,
      onJob: (message, job) async {
        handled.add(job.id);
        if (!jobHandled.isCompleted) jobHandled.complete();
      },
      deliver: (job, runId, sessionKey, text) async {
        delivered.add(runId);
      },
      duplicatePolicy: DeliveryDuplicatePolicy.review,
    );
    store.delayNextSave = true;

    final tick = scheduler.tick();
    await store.saveStarted.future.timeout(const Duration(seconds: 1));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(handled, isEmpty,
        reason: 'tick publik tidak boleh melewati recovery startup');
    expect(delivered, isEmpty);

    store.releaseSave.complete();
    await tick.timeout(const Duration(seconds: 2));

    expect(store.deadLetters(), hasLength(1));
    expect(store.deadLetters().single.deadLetterRunId, 'run-inflight');
    expect(handled, contains(nextJob.id));
    expect(delivered, isEmpty);
  });

}
