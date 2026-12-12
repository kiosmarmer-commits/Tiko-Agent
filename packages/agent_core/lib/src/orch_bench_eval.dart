/// GAP-8 (docs/42): evaluasi orkestrasi OrchBench-style deterministik
/// (arXiv 2607.25656, ClawArena-Team arXiv 2606.31174).
///
/// Rencana orkestrasi direpresentasikan sebagai daftar langkah beranotasi
/// kapabilitas '[cap:nama]'. Skor murni deterministik: coverage kapabilitas
/// wajib, penalti langkah duplikat, dan pelanggaran urutan prasyarat.
class OrchPlanCase {
  const OrchPlanCase({
    required this.taskId,
    required this.requiredCapabilities,
    this.prerequisitePairs = const [],
  });

  final String taskId;

  /// Kapabilitas yang wajib muncul di rencana (bentuk '[cap:id]').
  final List<String> requiredCapabilities;

  /// Pasangan (sebelum, sesudah): indeks pertama 'sebelum' harus < indeks
  /// pertama 'sesudah'. Kapabilitas yang absen dinilai oleh coverage.
  final List<(String, String)> prerequisitePairs;
}

class OrchPlanScore {
  const OrchPlanScore({
    required this.coverage,
    required this.duplicateSteps,
    required this.orderViolations,
    required this.steps,
  });

  final double coverage;
  final int duplicateSteps;
  final int orderViolations;
  final int steps;

  double get score {
    if (steps == 0) return 0;
    var s = coverage;
    s -= 0.1 * duplicateSteps;
    s -= 0.1 * orderViolations;
    return s.clamp(0.0, 1.0);
  }

  Map<String, dynamic> toJson() => {
        'coverage': double.parse(coverage.toStringAsFixed(4)),
        'duplicate_steps': duplicateSteps,
        'order_violations': orderViolations,
        'steps': steps,
        'score': double.parse(score.toStringAsFixed(4)),
      };
}

OrchPlanScore scoreOrchPlan({
  required List<String> planSteps,
  required OrchPlanCase testCase,
}) {
  final firstIndex = <String, int>{};
  final seen = <String, int>{};
  for (var i = 0; i < planSteps.length; i++) {
    final step = planSteps[i].toLowerCase();
    for (final m
        in RegExp(r'\[cap:([a-z0-9_\-]+)\]').allMatches(step)) {
      final cap = m.group(1)!;
      firstIndex.putIfAbsent(cap, () => i);
    }
    final normalized = step.replaceAll(RegExp(r'\s+'), ' ').trim();
    seen[normalized] = (seen[normalized] ?? 0) + 1;
  }
  final required = testCase.requiredCapabilities
      .map((c) => c.toLowerCase())
      .toList();
  final missing = required.where((c) => !firstIndex.containsKey(c)).length;
  final coverage =
      required.isEmpty ? 1.0 : (required.length - missing) / required.length;
  final duplicates = seen.values.where((n) => n > 1).length;
  var violations = 0;
  for (final (before, after) in testCase.prerequisitePairs) {
    final bi = firstIndex[before.toLowerCase()];
    final ai = firstIndex[after.toLowerCase()];
    if (bi == null || ai == null) continue;
    if (bi >= ai) violations++;
  }
  return OrchPlanScore(
    coverage: coverage,
    duplicateSteps: duplicates,
    orderViolations: violations,
    steps: planSteps.length,
  );
}
