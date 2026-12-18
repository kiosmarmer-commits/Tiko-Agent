import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

PlanStep _step(int index, String text) => PlanStep(index: index, text: text);

PlanStepOutcome _outcome(PlanStep step, bool done, [String? notes]) =>
    PlanStepOutcome(step: step, done: done, skipped: !done, notes: notes);

void main() {
  test('retries a failed step once and applies one refinement', () async {
    final step = _step(1, 'buat laporan');
    var attempts = 0;
    final result = await const PlanExecutePipeline().run(
      goal: 'buat laporan',
      planner: (goal) async => [step],
      executor: (step, total, priorFailure) async {
        attempts++;
        return _outcome(step, attempts == 2, 'percobaan $attempts');
      },
      verifier: (outcomes) async => 'verifikasi awal',
      refiner: (goal, verification, outcomes) async => 'verifikasi diperbaiki',
    );
    expect(attempts, 2);
    expect(result.success, isTrue);
    expect(result.refined, isTrue);
    expect(result.verification, 'verifikasi diperbaiki');
  });

  test(
    'replans only unfinished work and does not repeat completed steps',
    () async {
      final first = _step(1, 'langkah selesai');
      final failed = _step(2, 'langkah gagal');
      final replacement = _step(3, 'langkah pengganti');
      final executed = <String>[];
      final result = await const PlanExecutePipeline(maxReplans: 1).run(
        goal: 'tujuan',
        planner: (goal) async => [first, failed],
        executor: (step, total, priorFailure) async {
          executed.add(step.text);
          final done = step == first || step == replacement;
          return _outcome(step, done);
        },
        verifier: (outcomes) async => 'ada gap',
        replanner: (goal, outcomes, verification) async => [replacement],
      );
      expect(executed, [
        first.text,
        failed.text,
        failed.text,
        replacement.text,
      ]);
      expect(result.replans, 1);
      expect(result.success, isTrue);
      expect(result.outcomes.where((o) => o.done).length, 2);
      expect(result.outcomes.where((o) => o.skipped).length, 1);
    },
  );

  test('empty plan fails closed without calling the executor', () async {
    var executed = false;
    final result = await const PlanExecutePipeline().run(
      goal: 'tujuan',
      planner: (goal) async => const [],
      executor: (step, total, priorFailure) async {
        executed = true;
        return _outcome(step, true);
      },
      verifier: (outcomes) async => '',
    );
    expect(executed, isFalse);
    expect(result.success, isFalse);
  });
}
