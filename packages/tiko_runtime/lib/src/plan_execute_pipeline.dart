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

class PlanExecutePipelineState {
  const PlanExecutePipelineState({
    required this.goal,
    required this.steps,
    required this.outcomes,
    required this.superseded,
    required this.nextStep,
    required this.replans,
    required this.verification,
  });

  final String goal;
  final List<PlanStep> steps;
  final List<PlanStepOutcome> outcomes;
  final List<PlanStepOutcome> superseded;
  final int nextStep;
  final int replans;
  final String verification;

  Map<String, dynamic> toJson() => {
        'goal': goal,
        'steps': [for (final step in steps) step.toJson()],
        'outcomes': [for (final outcome in outcomes) outcome.toJson()],
        'superseded': [for (final outcome in superseded) outcome.toJson()],
        'next_step': nextStep,
        'replans': replans,
        'verification': verification,
      };

  factory PlanExecutePipelineState.fromJson(Map<String, dynamic> json) {
    if (json['goal'] is! String ||
        json['steps'] is! List ||
        json['outcomes'] is! List ||
        json['superseded'] is! List ||
        json['next_step'] is! num ||
        json['replans'] is! num ||
        json['verification'] is! String) {
      throw const FormatException('invalid plan checkpoint schema');
    }
    final steps = json['steps'] as List;
    final nextStep = (json['next_step'] as num).toInt();
    final replans = (json['replans'] as num).toInt();
    if ((json['goal'] as String).isEmpty ||
        nextStep < 0 ||
        nextStep > steps.length ||
        replans < 0 ||
        steps.any((raw) => raw is! Map || raw['text'] is! String)) {
      throw const FormatException('invalid plan checkpoint values');
    }
    for (final key in ['outcomes', 'superseded']) {
      if ((json[key] as List).any((raw) => raw is! Map)) {
        throw const FormatException('invalid plan checkpoint outcomes');
      }
    }
    return PlanExecutePipelineState(
      goal: json['goal'] as String,
      steps: [
        for (final raw in steps)
          PlanStep.fromJson(Map<String, dynamic>.from(raw as Map)),
      ],
      outcomes: [
        for (final raw in json['outcomes'] as List)
          PlanStepOutcome.fromJson(Map<String, dynamic>.from(raw as Map)),
      ],
      superseded: [
        for (final raw in json['superseded'] as List)
          PlanStepOutcome.fromJson(Map<String, dynamic>.from(raw as Map)),
      ],
      nextStep: nextStep,
      replans: replans,
      verification: json['verification'] as String,
    );
  }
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
    PlanExecutePipelineState? resume,
    Future<void> Function(PlanExecutePipelineState state)? onStateChange,
  }) async {
    final shouldPlan = resume == null ||
        (resume.steps.isEmpty &&
            resume.nextStep == 0 &&
            resume.outcomes.isEmpty &&
            resume.superseded.isEmpty);
    final outcomes = shouldPlan
        ? <PlanStepOutcome>[]
        : List<PlanStepOutcome>.of(resume.outcomes);
    final superseded = shouldPlan
        ? <PlanStepOutcome>[]
        : List<PlanStepOutcome>.of(resume.superseded);
    var steps = shouldPlan
        ? await planner(goal)
        : List<PlanStep>.of(resume.steps);
    var replans = resume?.replans ?? 0;
    var verification = resume?.verification ?? '';
    var startIndex = resume?.nextStep ?? 0;

    Future<void> checkpoint(int nextStep) async {
      await onStateChange?.call(
        PlanExecutePipelineState(
          goal: goal,
          steps: List<PlanStep>.of(steps),
          outcomes: List<PlanStepOutcome>.of(outcomes),
          superseded: List<PlanStepOutcome>.of(superseded),
          nextStep: nextStep,
          replans: replans,
          verification: verification,
        ),
      );
    }

    if (shouldPlan) await checkpoint(0);
    while (steps.isNotEmpty) {
      for (var i = startIndex; i < steps.length; i++) {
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
        await checkpoint(i + 1);
      }
      startIndex = 0;
      verification = await verifier(outcomes);
      await checkpoint(steps.length);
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
      await checkpoint(0);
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
    await checkpoint(steps.length);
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
