import 'package:agent_scheduler/agent_scheduler.dart';
import 'package:test/test.dart';

/// Meniru kontrak runner produksi (`_SchedulerJobRunner.onJob`): run gagal
/// dicatat lewat `store.recordFailure` SEBELUM exception dilempar ulang ke
/// Scheduler — itulah sumber `failureStreak` yang dibaca circuit breaker.
JobHandler failingHandler(JobStore store, Object error) {
  return (message, job) async {
    store.recordFailure(job.id, error);
    throw error;
  };
}

void main() {
  Job dueJob(JobStore store) {
    final job = store.add(
      cron: '* * * * *',
      prompt: 'pekerjaan gagal',
      channel: 'cli',
      userKey: 'u',
    );
    job.nextRun = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    return job;
  }

  test('circuit breaker: streak mencapai cap → pause otomatis + event', () async {
    final store = JobStore();
    final job = dueJob(store);
    final paused = <(Job, int)>[];
    final scheduler = Scheduler(
      store: store,
      onJob: failingHandler(store, StateError('provider down')),
      maxJobFailureStreak: 2,
      onJobAutoPaused: (job, streak, error) => paused.add((job, streak)),
    );

    await scheduler.tick();
    expect(job.paused, isFalse, reason: 'satu kegagalan belum mencapai cap');

    await scheduler.tick();
    expect(job.paused, isTrue, reason: 'dua kegagalan berturut-turut');
    expect(job.failureStreak, 2);
    expect(paused, hasLength(1));
    expect(paused.single.$2, 2);

    // Setelah pause: tidak diklaim lagi oleh tick berikutnya.
    final due = store.claimDue(DateTime.now().toUtc());
    expect(due, isEmpty);
  });

  test('default (cap 0) = off: job gagal terus tetap diklaim ulang', () async {
    final store = JobStore();
    final job = dueJob(store);
    final paused = <(Job, int)>[];
    final scheduler = Scheduler(
      store: store,
      onJob: failingHandler(store, StateError('rusak')),
      onJobAutoPaused: (job, streak, error) => paused.add((job, streak)),
    );

    for (var i = 0; i < 4; i++) {
      await scheduler.tick();
    }
    expect(job.paused, isFalse, reason: 'cap 0 = perilaku at-least-once lama');
    expect(job.failureStreak, 4);
    expect(paused, isEmpty);

    final due = store.claimDue(DateTime.now().toUtc());
    expect(due, hasLength(1), reason: 'job tetap di-retry tiap tick');
  });

  test('sukses mereset streak; resume manual juga mereset streak', () async {
    final store = JobStore();
    final job = dueJob(store);
    final scheduler = Scheduler(
      store: store,
      onJob: failingHandler(store, StateError('gagal')),
      maxJobFailureStreak: 2,
    );

    await scheduler.tick();
    expect(job.failureStreak, 1);

    // Run sukses berikutnya menghapus streak (runner produksi memanggil
    // recordSuccess setelah giliran agent sukses).
    scheduler.stop();
    final healthy = Scheduler(
      store: store,
      onJob: (message, job) async => store.recordSuccess(job.id),
      maxJobFailureStreak: 2,
    );
    await healthy.tick();
    expect(job.failureStreak, 0);
    expect(job.paused, isFalse);

    // Dua kegagalan lagi → pause. Run sukses tadi mengosongkan
    // pendingRunAt dan nextRun sudah maju, jadi paksa due lagi.
    final breaking = Scheduler(
      store: store,
      onJob: failingHandler(store, StateError('gagal lagi')),
      maxJobFailureStreak: 2,
    );
    job.nextRun = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    await breaking.tick();
    await breaking.tick();
    expect(job.paused, isTrue);
    expect(store.update(job.id, paused: false)!.failureStreak, 0);
    expect(store.setPaused(job.id, false)!.failureStreak, 0);
  });
}
