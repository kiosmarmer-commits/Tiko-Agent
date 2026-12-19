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

  test('resume continues from the last durable step without planning again', () async {
    final first = _step(1, 'langkah satu');
    final second = _step(2, 'langkah dua');
    var plannerCalls = 0;
    PlanExecutePipelineState? lastState;
    await expectLater(
      const PlanExecutePipeline().run(
        goal: 'tujuan',
        planner: (goal) async {
          plannerCalls++;
          return [first, second];
        },
        executor: (step, total, priorFailure) async {
          if (step == second) throw StateError('crash');
          return _outcome(step, true);
        },
        verifier: (outcomes) async => 'belum diverifikasi',
        onStateChange: (state) async {
          lastState = state;
        },
      ),
      throwsA(isA<StateError>()),
    );
    expect(lastState, isNotNull);
    expect(lastState!.nextStep, 1);
    final resumedSteps = <String>[];
    final result = await const PlanExecutePipeline().run(
      goal: 'tujuan',
      planner: (goal) async {
        plannerCalls++;
        return [first, second];
      },
      executor: (step, total, priorFailure) async {
        resumedSteps.add(step.text);
        return _outcome(step, true);
      },
      verifier: (outcomes) async => 'verifikasi akhir',
      resume: lastState,
    );
    expect(plannerCalls, 1);
    expect(resumedSteps, [second.text]);
    expect(result.success, isTrue);
    expect(result.outcomes, hasLength(2));
  });

  test('resume before the first planner checkpoint starts planning once', () async {
    final step = _step(1, 'langkah pertama');
    var plannerCalls = 0;
    final result = await const PlanExecutePipeline().run(
      goal: 'tujuan',
      planner: (goal) async {
        plannerCalls++;
        return [step];
      },
      executor: (step, total, priorFailure) async => _outcome(step, true),
      verifier: (outcomes) async => 'verifikasi',
      resume: PlanExecutePipelineState(
        goal: 'tujuan',
        steps: const [],
        outcomes: const [],
        superseded: const [],
        nextStep: 0,
        replans: 0,
        verification: '',
      ),
    );
    expect(plannerCalls, 1);
    expect(result.success, isTrue);
  });
}
