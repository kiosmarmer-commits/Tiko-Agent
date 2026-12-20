import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';
import 'page_header.dart';
import 'refresh_icon_button.dart';
import 'tool_output_tail.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// Run-inspector (GUI-P2-04): snapshot turn agent aktif + riwayat terbaru
/// dengan langkah tool per run — read-only via `GET /v1/runs`. Dibawahnya
/// DAG run team Fase C (E5) — read-only via `GET /v1/teams/runs`.
class RunsPage extends StatelessWidget {
  const RunsPage({
    super.key,
    required this.snapshot,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.surfaceSection,
    this.teamRuns,
    this.agentSnapshot,
    this.onResumeAgentRun,
    this.onReplayAgentRun,
  });

  final RunsSnapshot? snapshot;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;

  /// Hermes S8: seksi surface A2UI dinamis yang dirender di atas konten.
  final Widget? surfaceSection;

  /// Laporan run team (`BotTeamStore.listRunReports`); null = belum dimuat.
  final List<Map<String, dynamic>>? teamRuns;

  final Map<String, dynamic>? agentSnapshot;
  final Future<void> Function(String id)? onResumeAgentRun;
  final Future<void> Function(String id)? onReplayAgentRun;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final snap = snapshot;
    final total = snap == null ? 0 : snap.active.length + snap.recent.length;
    return Column(
      children: [
        PageHeader(
          title: 'Runs',
          subtitle: snap == null
              ? loc.runsSubtitleEmpty
              : loc.runsSubtitle(
                  snap.active.length,
                  snap.recent.length,
                  snap.truncated ? loc.truncatedSuffix : '',
                  total,
                ),
          online: online,
          trailing: onRefresh == null
              ? null
              : RefreshIconButton(
                  tooltip: loc.reloadTooltip,
                  onPressed: onRefresh,
                  refreshing: loading,
                ),
        ),
        if (surfaceSection != null) surfaceSection!,
        if (loading) StatusViews.loadingBanner(context),
        if (error != null)
            StatusViews.errorBanner(context, error!, onRetry: onRefresh),
        Expanded(
          child: !hasContent(snap, teamRuns, agentSnapshot)
              ? StatusViews.empty(
                  context,
                  message: snap == null
                      ? locOf(context).noSnapshot
                      : locOf(context).noRunsRecorded,
                )
              : ListView(
                      padding: const EdgeInsets.only(bottom: 16),
                      children: [
                        if (snap != null && snap.active.isNotEmpty) ...[
                          _SectionLabel(loc.sectionActive),
                          for (final run in snap.active)
                            _RunTile(run: run, active: true),
                        ],
                        if (snap != null && snap.recent.isNotEmpty) ...[
                          _SectionLabel(loc.sectionHistory),
                          for (final run in snap.recent)
                            _RunTile(run: run, active: false),
                        ],
                        if (snap?.cost != null) ...[
                          _SectionLabel(
                              loc.sectionCost(snap!.cost!.days)),
                          _CostCard(summary: snap.cost!),
                        ],
                        if (agentSnapshot != null &&
                            _agentList(agentSnapshot, 'runs').isNotEmpty) ...[
                          const _SectionLabel('Agentic runs'),
                          for (final run in _agentList(agentSnapshot, 'runs'))
                            _AgentRunTile(
                              run: run,
                              onResume: run['kind'] == 'plan_execute'
                                  ? onResumeAgentRun
                                  : null,
                              onReplay: run['kind'] == 'chat'
                                  ? onReplayAgentRun
                                  : null,
                            ),
                        ],
                        if (agentSnapshot != null &&
                            _agentList(agentSnapshot, 'guardrails').isNotEmpty) ...[
                          const _SectionLabel('Guardrail decisions'),
                          for (final decision
                              in _agentList(agentSnapshot, 'guardrails'))
                            _GuardrailTile(decision: decision),
                        ],
                        if (agentSnapshot != null &&
                            _agentList(agentSnapshot, 'evaluations').isNotEmpty) ...[
                          const _SectionLabel('Evaluations'),
                          for (final evaluation
                              in _agentList(agentSnapshot, 'evaluations'))
                            _EvaluationTile(report: evaluation),
                        ],
                        if (teamRuns != null) ...[
                          _SectionLabel(loc.sectionTeamRuns),
                          if (teamRuns!.isEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                              child: Text(locOf(context).noTeamRuns,
                                  style: TextStyle(
                                      color: context.simpulMuted)),
                            ),
                          for (final report in teamRuns!)
                            _TeamRunTile(report: report),
                        ],
                      ],
                    ),
        ),
      ],
    );
  }
}

/// Bila kedua sumber kosong (turn & team run) → halaman menampilkan empty
/// state; run-team section tampil walau snapshot turn kosong/nnull.
bool hasContent(
  RunsSnapshot? snap,
  List<Map<String, dynamic>>? teamRuns, [
  Map<String, dynamic>? agentSnapshot,
]) =>
    (snap != null && (snap.active.isNotEmpty || snap.recent.isNotEmpty)) ||
    (teamRuns != null && teamRuns.isNotEmpty) ||
    (snap?.cost != null && snap!.cost!.totalTurns > 0) ||
    (agentSnapshot != null &&
        (_agentList(agentSnapshot, 'runs').isNotEmpty ||
            _agentList(agentSnapshot, 'guardrails').isNotEmpty ||
            _agentList(agentSnapshot, 'evaluations').isNotEmpty));

List<Map<String, dynamic>> _agentList(
  Map<String, dynamic>? snapshot,
  String key,
) => [
      for (final item in snapshot?[key] as List? ?? const [])
        if (item is Map) Map<String, dynamic>.from(item),
    ];

class _AgentRunTile extends StatelessWidget {
  const _AgentRunTile({
    required this.run,
    this.onResume,
    this.onReplay,
  });

  final Map<String, dynamic> run;
  final Future<void> Function(String id)? onResume;
  final Future<void> Function(String id)? onReplay;

  @override
  Widget build(BuildContext context) {
    final id = '${run['id'] ?? ''}';
    final traces = _agentList(run, 'traces');
    final checkpoint = run['checkpoint'];
    final nextStep = checkpoint is Map
        ? checkpoint['next_step'] ?? run['next_step']
        : run['next_step'];
    final answer = run['answer']?.toString() ?? '';
    final error = run['error']?.toString() ?? '';
    return ExpansionTile(
      title: Text(
        run['input']?.toString().isEmpty ?? true
            ? id
            : run['input'].toString(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${run['kind'] ?? 'chat'} · ${run['status'] ?? 'unknown'}'
        '${run['session_id'] == null ? '' : ' · ${run['session_id']}'}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      children: [
        if (answer.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(answer),
          ),
        if (error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(error, style: TextStyle(color: context.simpulDanger)),
          ),
        if (nextStep != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Checkpoint next step: $nextStep'),
          ),
        if (traces.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('No tool traces recorded.'),
          )
        else
          for (final trace in traces)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                '${trace['tool'] ?? '-'} · ${trace['verdict'] ?? '-'}'
                '${trace['is_error'] == true ? ' · error' : ''}',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
        if (onResume != null || onReplay != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                if (onResume != null)
                  ElevatedButton(
                    onPressed: () => onResume!(id),
                    child: const Text('Resume'),
                  ),
                if (onResume != null && onReplay != null)
                  const SizedBox(width: 8),
                if (onReplay != null)
                  OutlinedButton(
                    onPressed: () => onReplay!(id),
                    child: const Text('Replay'),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _GuardrailTile extends StatelessWidget {
  const _GuardrailTile({required this.decision});

  final Map<String, dynamic> decision;

  @override
  Widget build(BuildContext context) {
    final rules = (decision['rule_ids'] as List? ?? const [])
        .map((rule) => rule.toString())
        .toList();
    return ListTile(
      dense: true,
      leading: const Icon(Icons.shield_outlined),
      title: Text('${decision['stage'] ?? 'guard'} · ${decision['action'] ?? ''}'),
      subtitle: Text(
        '${decision['tool'] ?? 'content'}'
        '${rules.isEmpty ? '' : ' · ${rules.join(', ')}'}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class _EvaluationTile extends StatelessWidget {
  const _EvaluationTile({required this.report});

  final Map<String, dynamic> report;

  @override
  Widget build(BuildContext context) {
    final status = report['status']?.toString() ??
        (report['gate_passed'] == true ? 'pass' : 'fail');
    return ListTile(
      dense: true,
      leading: const Icon(Icons.check_circle_outline),
      title: Text('${report['suite'] ?? 'evaluation'}'),
      subtitle: Text('score ${report['score'] ?? '-'} · $status'),
    );
  }
}

class _CostCard extends StatelessWidget {
  const _CostCard({required this.summary});

  final CostSummary summary;

  String _successRate(int success, int turns) =>
      turns == 0 ? '-' : '${((success / turns) * 100).round()}%';

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            loc.costSummaryLine(
              summary.totalTurns,
              summary.totalTokensUsed,
              summary.totalToolCalls,
              _successRate(summary.totalSuccess, summary.totalTurns),
            ),
            style: TextStyle(color: context.simpulMuted, fontSize: 12),
          ),
          const SizedBox(height: 6),
          if (summary.buckets.isEmpty)
            Text(loc.noActivityWindow(summary.days),
                style: TextStyle(color: context.simpulMuted, fontSize: 12))
          else
            Table(
              columnWidths: const {
                0: FlexColumnWidth(3),
                1: FlexColumnWidth(1.5),
                2: FlexColumnWidth(2),
                3: FlexColumnWidth(1.5),
              },
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                TableRow(
                  decoration: BoxDecoration(
                      color: context.simpulMuted.withValues(alpha: 0.08)),
                  children: [
                    const _CostHeader('CHART'),
                    _CostHeader(loc.costHeaderTurn),
                    _CostHeader(loc.costHeaderToken),
                    _CostHeader(loc.costHeaderSuccess),
                  ],
                ),
                for (final b in summary.buckets.take(10))
                  TableRow(children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text(b.key,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    Text('${b.turns}'),
                    Text('${b.tokensUsed}'),
                    Text(_successRate(b.success, b.turns)),
                  ]),
              ],
            ),
        ],
      ),
    );
  }
}

class _CostHeader extends StatelessWidget {
  const _CostHeader(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(label,
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: context.simpulMuted)),
      );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(text,
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: context.simpulMuted)),
      );
}

class _RunTile extends StatelessWidget {
  const _RunTile({required this.run, required this.active});
  final RunEntry run;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final danger = (!active && run.success == false) || run.error != null;
    final badgeColor = active
        ? context.simpulInfo
        : danger
            ? context.simpulDanger
            : context.simpulSuccess;
    final loc = locOf(context);
    final badgeText = active
        ? 'RUNNING'
        : run.state == 'error'
            ? 'ERROR'
            : (run.success == false ? loc.badgeFailed : loc.badgeDone);
    return ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      title: Text(run.input.isEmpty ? loc.noInput : run.input,
          maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${run.session} \u00b7 ${run.channel}'
        '${run.subagent && run.parent != null ? ' \u00b7 ${loc.subagentFrom(run.parent!)}' : ''}'
        ' \u00b7 ${loc.stepsCount(run.steps.length)}'
        '${run.tokensUsed > 0 ? ' \u00b7 ${loc.tokensSuffix(run.tokensUsed)}' : ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: context.simpulMuted, fontSize: 12),
      ),
      leading: run.subagent
          ? const Icon(Icons.account_tree_outlined)
          : const Icon(Icons.play_circle_outline),
      // UI-UX (docs/111): badge status beranimasi — polling runs membuat
      // RUNNING→DONE/ERROR berganti seketika; warna & label kini transisi.
      trailing: AnimatedContainer(
        duration: prefersReducedMotion(context)
            ? Duration.zero
            : TikoMotion.durationSm,
        curve: TikoMotion.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: badgeColor.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(20),
        ),
        child: AnimatedSwitcher(
          duration: prefersReducedMotion(context)
              ? Duration.zero
              : TikoMotion.durationSm,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: child,
          ),
          child: Text(badgeText,
              key: ValueKey(badgeText),
              style: TextStyle(
                  color: badgeColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w700)),
        ),
      ),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Text(run.answer == null && run.error == null
              ? loc.noAnswerYet
              : (run.error ?? run.answer ?? '')),
        ),
        if (run.steps.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(loc.noToolCalls,
                style: TextStyle(color: context.simpulMuted)),
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(loc.toolStepsTitle(run.steps.length),
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.simpulMuted)),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: context.simpulPanel,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: context.simpulBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final step in run.steps)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 1),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${step.isError ? '\u00d7' : '\u2713'} ${step.tool} '
                                '[${step.verdict}] ${step.durationMs}ms',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  color: step.isError
                                      ? context.simpulDanger
                                      : context.simpulSuccess,
                                ),
                              ),
                              // UI-UX (docs/115): ekor output tersanitasi
                              // per langkah — data nyata run inspector.
                              if (step.outputTail != null &&
                                  step.outputTail!.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    left: 12,
                                    top: 1,
                                    bottom: 2,
                                  ),
                                  child: ToolOutputTail(
                                    tail: step.outputTail!,
                                    compact: true,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// E5 — DAG view run team: laporan orkestrasi Fase C (`/v1/teams/runs`)
/// dirender read-only; ketuk untuk membuka DAG rencana per task.
class _TeamRunTile extends StatelessWidget {
  const _TeamRunTile({required this.report});

  final Map<String, dynamic> report;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final success = report['success'] == true;
    final badgeColor = success ? context.simpulSuccess : context.simpulDanger;
    final plan = (report['plan'] as List? ?? const []).length;
    return ListTile(
      dense: true,
      leading: const Icon(Icons.account_tree_outlined),
      title: Text(
        report['goal']?.toString().isEmpty ?? true
            ? loc.noGoal
            : report['goal'].toString(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        loc.teamRunSubtitle(
          '${report['run_id'] ?? '-'}',
          plan,
          '${report['tokens_used'] ?? 0}',
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: context.simpulMuted, fontSize: 12),
      ),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: badgeColor.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          success ? loc.badgeSuccess : loc.badgeFailed,
          style: TextStyle(
              color: badgeColor, fontSize: 10, fontWeight: FontWeight.w700),
        ),
      ),
      onTap: () {
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (sheetContext) => DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.75,
            maxChildSize: 0.95,
            builder: (sheetContext, controller) => _TeamRunDagSheet(
              report: report,
              scrollController: controller,
            ),
          ),
        );
      },
    );
  }
}

class _TeamRunDagSheet extends StatelessWidget {
  const _TeamRunDagSheet({required this.report, required this.scrollController});

  final Map<String, dynamic> report;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final tasks = teamRunPlanTasks(report);
    final danger = context.simpulDanger;
    final success = context.simpulSuccess;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.account_tree_outlined, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  loc.dagRunTitle('${report['run_id'] ?? '-'}'),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: loc.closeButton,
                icon: const Icon(Icons.close_outlined),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            loc.dagHeaderLine(
              '${report['goal'] ?? '-'}',
              '${report['plan_source'] ?? '-'}',
            ),
            style: TextStyle(color: context.simpulMuted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView(
              controller: scrollController,
              children: [
                if (tasks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Rencana DAG tidak tersedia pada laporan ini.',
                      style: TextStyle(color: context.simpulMuted),
                    ),
                  )
                else
                  for (final task in tasks) ...[
                    Padding(
                      padding: EdgeInsets.only(left: task.level * 24.0),
                      child: Row(
                        children: [
                          Text(
                            task.level == 0 ? '\u25cf' : '\u2514\u2500',
                            style: TextStyle(
                              fontSize: 12,
                              color: task.ok == null
                                  ? context.simpulMuted
                                  : task.ok == true
                                      ? success
                                      : danger,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            task.id,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (task.agentId != null &&
                              task.agentId!.isNotEmpty)
                            Text(
                              task.agentId!,
                              style: TextStyle(
                                fontSize: 11,
                                color: context.simpulInfo,
                              ),
                            ),
                          const Spacer(),
                          if (task.ok != null)
                            Text(
                              task.ok == true ? loc.taskOk : loc.taskFailed,
                              style: TextStyle(
                                fontSize: 11,
                                color: task.ok == true ? success : danger,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(
                          left: task.level * 24.0 + 20, bottom: 2),
                      child: Text(
                        task.prompt,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: context.simpulMuted, fontSize: 12),
                      ),
                    ),
                    if (task.dependsOn.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.only(
                            left: task.level * 24.0 + 20, bottom: 6),
                        child: Text(
                          'depends: ${task.dependsOn.join(', ')}',
                          style: TextStyle(
                              color: context.simpulMuted,
                              fontSize: 11,
                              fontFamily: 'monospace'),
                        ),
                      ),
                  ],
                const Divider(height: 24),
                Text(loc.synthesisTitle,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.simpulMuted)),
                const SizedBox(height: 4),
                Text(
                  (report['synthesis'] as String?)?.trim().isEmpty ?? true
                      ? loc.emptySynthesis
                      : report['synthesis'].toString(),
                ),
                if (report['review'] != null &&
                    (report['review'] as String).trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(loc.reviewTitle,
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: context.simpulMuted)),
                  const SizedBox(height: 4),
                  Text(report['review'].toString()),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Satu baris task DAG (terurai dari laporan run team).
class TeamRunPlanTask {
  TeamRunPlanTask({
    required this.id,
    required this.prompt,
    required this.agentId,
    required this.dependsOn,
    required this.level,
    this.ok,
  });

  final String id;
  final String prompt;
  final String? agentId;
  final List<String> dependsOn;

  /// Kedalaman dependensi (0 = tanpa depends_on) — untuk indentasi pohon.
  final int level;

  /// null = task belum dieksekusi / tidak ada node record.
  final bool? ok;
}

/// Mengurai `plan` + `nodes` dari laporan run team menjadi barisan task
/// terurut level DAG (lalu urut rencana). Membersih prompt pendek & aman
/// terhadap laporan korup (fail-closed: task tanpa id dilompati).
List<TeamRunPlanTask> teamRunPlanTasks(Map<String, dynamic> report) {
  final plan = (report['plan'] as List? ?? const []);
  final deps = <String, List<String>>{};
  final order = <String>[];
  for (final raw in plan) {
    if (raw is! Map) continue;
    final id = raw['id']?.toString() ?? '';
    if (id.isEmpty || order.contains(id)) continue;
    order.add(id);
    deps[id] = [
      for (final d in (raw['depends_on'] as List? ?? const []))
        if (d.toString().isNotEmpty) d.toString(),
    ];
  }
  bool? statusOf(String id) {
    for (final n in (report['nodes'] as List? ?? const [])) {
      if (n is! Map) continue;
      if (n['node_id']?.toString() == id) return n['ok'] == true;
    }
    return null;
  }

  final tasks = <TeamRunPlanTask>[];
  for (final id in order) {
    Map? spec;
    for (final raw in plan) {
      if (raw is Map && raw['id']?.toString() == id) spec = raw;
    }
    final dependsOn = deps[id] ?? const <String>[];
    tasks.add(
      TeamRunPlanTask(
        id: id,
        prompt:
            (spec?['prompt']?.toString() ?? '').trim(),
        agentId: spec?['agent_id']?.toString(),
        dependsOn: dependsOn,
        level: _dagLevel(id, deps),
        ok: statusOf(id),
      ),
    );
  }
  tasks.sort((a, b) {
    final c = a.level.compareTo(b.level);
    return c != 0 ? c : order.indexOf(a.id).compareTo(order.indexOf(b.id));
  });
  return tasks;
}

int _dagLevel(String id, Map<String, List<String>> deps,
    {Set<String>? visiting}) {
  final direct = deps[id];
  if (direct == null || direct.isEmpty) return 0;
  final seen = visiting ?? <String>{};
  if (!seen.add(id)) return 0;
  var max = -1;
  for (final dep in direct) {
    if (!deps.containsKey(dep)) continue;
    final l = _dagLevel(dep, deps, visiting: seen);
    if (l > max) max = l;
  }
  return max + 1;
}
