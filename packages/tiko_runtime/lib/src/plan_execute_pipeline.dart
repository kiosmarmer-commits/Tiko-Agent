import 'plan_execute_runtime.dart';

typedef PlanExecutePlanner = Future<List<PlanStep>> Function(String goal);
typedef PlanExecuteStepRunner =
    Future<PlanStepOutcome> Function(
      PlanStep step,
      int total,
      String? priorFailure,
    );
typedef PlanExecuteVerifier =
    Future<String> Function(List<PlanStepOutcome> outcomes);
typedef PlanExecuteReplanner =
    Future<List<PlanStep>> Function(
      String goal,
      List<PlanStepOutcome> outcomes,
      String verification,
    );
typedef PlanExecuteRefiner =
    Future<String?> Function(
      String goal,
      String verification,
      List<PlanStepOutcome> outcomes,
    );

class PlanExecutePipelineResult {
  const PlanExecutePipelineResult({
    required this.outcomes,
    required this.verification,
    required this.report,
    required this.success,
    required this.replans,
    required this.refined,
  });

  final List<PlanStepOutcome> outcomes;
  final String verification;
  final String report;
  final bool success;
  final int replans;
  final bool refined;
}

class PlanExecutePipeline {
  const PlanExecutePipeline({this.maxReplans = 1, this.selfRefine = true});

  final int maxReplans;
  final bool selfRefine;

  Future<PlanExecutePipelineResult> run({
    required String goal,
    required PlanExecutePlanner planner,
    required PlanExecuteStepRunner executor,
    required PlanExecuteVerifier verifier,
    PlanExecuteReplanner? replanner,
    PlanExecuteRefiner? refiner,
  }) async {
    final outcomes = <PlanStepOutcome>[];
    final superseded = <PlanStepOutcome>[];
    var steps = await planner(goal);
    var replans = 0;
    var verification = '';
    while (steps.isNotEmpty) {
      for (var i = 0; i < steps.length; i++) {
        final step = steps[i];
        var outcome = await executor(step, steps.length, null);
        if (!outcome.done) {
          outcome = await executor(step, steps.length, outcome.notes);
        }
        outcomes.add(
          PlanStepOutcome(
            step: step,
            done: outcome.done,
            skipped: !outcome.done,
            notes: outcome.notes,
            verified: outcome.verified,
          ),
        );
      }
      verification = await verifier(outcomes);
      if (outcomes.every((outcome) => outcome.done) || replanner == null) {
        break;
      }
      if (replans >= maxReplans) break;
      final completedTexts = outcomes
          .where((outcome) => outcome.done)
          .map((outcome) => _normalize(outcome.step.text))
          .toSet();
      final replanned = await replanner(goal, outcomes, verification);
      final nextSteps = replanned
          .where((step) => !completedTexts.contains(_normalize(step.text)))
          .toList();
      if (nextSteps.isEmpty) break;
      superseded.addAll(outcomes.where((outcome) => !outcome.done));
      outcomes.removeWhere((outcome) => !outcome.done);
      steps = nextSteps;
      replans++;
    }
    final allOutcomes = [...outcomes, ...superseded];
    var refined = false;
    if (selfRefine && refiner != null) {
      final revised = await refiner(goal, verification, allOutcomes);
      if (revised != null && revised.trim().isNotEmpty) {
        verification = revised.trim();
        refined = true;
      }
    }
    return PlanExecutePipelineResult(
      outcomes: allOutcomes,
      verification: verification,
      report: buildPlanExecuteReport(
        goal: goal,
        outcomes: allOutcomes,
        verification: verification,
      ),
      success: outcomes.isNotEmpty && outcomes.every((outcome) => outcome.done),
      replans: replans,
      refined: refined,
    );
  }

  String _normalize(String text) => text.trim().toLowerCase();
}
