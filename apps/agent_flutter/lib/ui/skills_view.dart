import 'result_snack.dart';
import 'package:flutter/material.dart';
import 'refresh_icon_button.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';
import 'page_header.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// Skills Manager (GUI-P1-03): list + feedback + lifecycle gate
/// (evaluate/approve/rollback) di atas `GET/POST /v1/skills/*`, satu sumber
/// data dengan web UI. Feedback hanya aktif untuk status trial/approved
/// sesuai gate `RuntimeSkillApi.recordFeedback`; feedback tidak pernah
/// mempromosikan skill (telemetry only pada metrik).
class SkillsPage extends StatefulWidget {
  const SkillsPage({
    super.key,
    required this.skills,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.surfaceSection,
    this.onFeedback,
    this.onUpdateTools,
    this.onEvaluate,
    this.onApprove,
    this.onRollback,
    this.onLoadHistory,
  });

  final List<SkillItem> skills;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;

  /// Hermes S8: seksi surface A2UI dinamis yang dirender di atas konten.
  final Widget? surfaceSection;
  final Future<bool> Function(String slug, bool positive)? onFeedback;

  /// R4: edit izin tools skill (chips) dari detail sheet.
  final Future<bool> Function(String slug, List<String> tools)? onUpdateTools;
  final Future<SkillGateOutcome> Function(String slug)? onEvaluate;
  final Future<SkillGateOutcome> Function(String slug)? onApprove;
  final Future<SkillGateOutcome> Function(String slug)? onRollback;
  final Future<List<SkillHistoryEntry>> Function(String slug)? onLoadHistory;

  @override
  State<SkillsPage> createState() => _SkillsPageState();
}

class _SkillsPageState extends State<SkillsPage> {
  String _query = '';

  List<SkillItem> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.skills;
    return widget.skills
        .where((s) =>
            s.slug.toLowerCase().contains(q) ||
            s.name.toLowerCase().contains(q) ||
            s.status.toLowerCase().contains(q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final skills = _filtered;
    return Column(
      children: [
        PageHeader(
          title: 'Skills',
          subtitle: loc.skillsSubtitle(widget.skills.length),
          online: widget.online,
          trailing: widget.onRefresh == null
              ? null
              : RefreshIconButton(
                  tooltip: loc.reloadTooltip,
                  onPressed: widget.onRefresh,
                  refreshing: widget.loading,
                ),
        ),
        if (widget.surfaceSection != null) widget.surfaceSection!,
        if (widget.loading) StatusViews.loadingBanner(context),
        if (widget.error != null)
            StatusViews.errorBanner(
              context,
              widget.error!,
              onRetry: widget.onRefresh,
            ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search_outlined),
              hintText: loc.filterSkillsHint,
              border: const OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Expanded(
          child: skills.isEmpty
              ? StatusViews.empty(
                  context,
                  message: _query.isEmpty
                      ? loc.noSkillsRegistered
                      : loc.noSkillsMatch,
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 16),
                  itemCount: skills.length,
                  itemBuilder: (context, i) {
                    final skill = skills[i];
                    return _SkillCard(
                      skill: skill,
                      onFeedback: widget.onFeedback,
                      onLifecycleAction: _runLifecycleAction,
                      onOpenDetail: () => _openDetail(context, skill),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _runLifecycleAction(
    BuildContext context,
    String action,
    SkillItem skill,
  ) async {
    final Future<SkillGateOutcome> Function(String)? callback = switch (action) {
      'evaluate' => widget.onEvaluate,
      'approve' => widget.onApprove,
      'rollback' => widget.onRollback,
      _ => null,
    };
    if (callback == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final loc = locOf(context);
    final okColor = context.simpulSuccess;
    final failColor = context.simpulDanger;
    try {
      final outcome = await callback(skill.slug);
      await widget.onLoadHistory?.call(skill.slug);
      messenger.showSnackBar(SnackBar(
        backgroundColor: outcome.ok ? okColor : failColor,
        content: Text(
          outcome.ok
              ? loc.actionOkToast(
                  skill.slug,
                  outcome.stage,
                  outcome.message.isEmpty ? '' : ' \u2014 ${outcome.message}',
                )
              : loc.actionFailToast(skill.slug, outcome.message),
        ),
      ));
    } catch (e) {
      if (!context.mounted) return;
      showStatusSnack(context, ok: false, message: loc.lifecycleActionFailed(action, skill.slug, e.toString()));
    }
  }

  Future<void> _editTools(BuildContext context, SkillItem skill) async {
    final controller = TextEditingController(text: skill.tools.join(', '));
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(locOf(context).skillsToolPermissionTitle(skill.slug)),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            labelText: locOf(context).skillsToolNameFieldLabel,
            hintText: locOf(context).skillsToolNameFieldHint,
            border: const OutlineInputBorder(),
          ),
          minLines: 2,
          maxLines: 4,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(locOf(context).cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(locOf(context).save),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final tools = [
      for (final t in controller.text.split(',')) t.trim(),
    ]..removeWhere((t) => t.isEmpty);
    final saved = await widget.onUpdateTools!(skill.slug, tools);
    messenger.showSnackBar(SnackBar(
      content: Text(saved
          ? 'Izin tools ${skill.slug} diperbarui (${tools.length} tool)'
          : 'Gagal memperbarui izin tools ${skill.slug}'),
    ));
  }

  Future<void> _openDetail(BuildContext context, SkillItem skill) async {
    final loc = locOf(context);
    final history = await widget.onLoadHistory?.call(skill.slug) ?? const <SkillHistoryEntry>[];
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(skill.name.isEmpty ? skill.slug : skill.name,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w600)),
                ),
                _StatusChip(status: skill.status),
              ],
            ),
            if (skill.description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(skill.description,
                  style: TextStyle(color: context.simpulMuted, fontSize: 13)),
            ],
            const SizedBox(height: 8),
            Text(
              [
                'v${skill.version}',
                if (skill.approvedBy != null) loc.approvedBy(skill.approvedBy!),
                if (skill.triggers.isNotEmpty) 'triggers: ${skill.triggers.join(', ')}',
                if (skill.tools.isNotEmpty) 'tools: ${skill.tools.join(', ')}',
              ].join(' \u00b7 '),
              style: TextStyle(color: context.simpulMuted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Flexible(
                  child: Text(
                    '${loc.usesCount(skill.uses)} \u00b7 ${loc.successPct((skill.successRate * 100).toStringAsFixed(0))}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 12),
                Icon(Icons.thumb_up_outlined,
                    size: 14, color: context.simpulMuted),
                const SizedBox(width: 4),
                Text('${skill.positive}'),
                const SizedBox(width: 12),
                Icon(Icons.thumb_down_outlined,
                    size: 14, color: context.simpulMuted),
                const SizedBox(width: 4),
                Text('${skill.negative}'),
              ],
            ),
            if (widget.onUpdateTools != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(locOf(context).skillsToolPermissions,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  TextButton.icon(
                    onPressed: () => _editTools(context, skill),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: Text(locOf(context).edit),
                  ),
                ],
              ),
              if (skill.tools.isEmpty)
                Text(locOf(context).skillsNoCustomPermissions,
                    style: TextStyle(
                        color: context.simpulMuted, fontSize: 12))
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final t in skill.tools)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: context.simpulAccent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(t,
                            style: const TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
            ],
            const SizedBox(height: 12),
            Text(loc.gateHistoryTitle(skill.slug),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            if (history.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(loc.noGateHistory,
                    style: TextStyle(color: context.simpulMuted, fontSize: 12)),
              )
            else
              for (final entry in history)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    entry.action == 'eval_failed' ? Icons.warning_amber_outlined : Icons.gavel_outlined,
                    color: entry.action == 'eval_failed'
                        ? context.simpulWarn
                        : context.simpulAccent,
                  ),
                  title: Text('${entry.action} \u00b7 ${entry.actor}'),
                  subtitle: Text(
                    [entry.at, if (entry.reason != null) entry.reason!].join(' \u00b7 '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _SkillCard extends StatelessWidget {
  const _SkillCard({
    required this.skill,
    required this.onFeedback,
    required this.onLifecycleAction,
    required this.onOpenDetail,
  });

  final SkillItem skill;
  final Future<bool> Function(String slug, bool positive)? onFeedback;
  final void Function(BuildContext, String, SkillItem) onLifecycleAction;
  final VoidCallback onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
        border: Border.all(color: context.simpulBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onOpenDetail,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    skill.slug,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                ),
                _StatusChip(status: skill.status),
                const Icon(Icons.chevron_right, size: 18),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                    text:
                        'v${skill.version} \u00b7 ${loc.usesCount(skill.uses)}'),
                const WidgetSpan(
                    child: SizedBox(width: 8),
                    alignment: PlaceholderAlignment.middle),
                WidgetSpan(
                  child: Icon(Icons.thumb_up_outlined,
                      size: 12, color: context.simpulMuted),
                  alignment: PlaceholderAlignment.middle,
                ),
                TextSpan(text: ' ${skill.positive}'),
                const WidgetSpan(
                    child: SizedBox(width: 8),
                    alignment: PlaceholderAlignment.middle),
                WidgetSpan(
                  child: Icon(Icons.thumb_down_outlined,
                      size: 12, color: context.simpulMuted),
                  alignment: PlaceholderAlignment.middle,
                ),
                TextSpan(text: ' ${skill.negative}'),
                TextSpan(
                    text:
                        ' \u00b7 ${loc.successPct((skill.successRate * 100).toStringAsFixed(0))}'),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: context.simpulMuted, fontSize: 12),
          ),
          if (skill.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                skill.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.simpulMuted, fontSize: 12),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(
                tooltip: skill.feedbackAllowed
                    ? loc.feedbackPositiveTooltip(skill.slug)
                    : loc.feedbackNotAllowedTooltip,
                onPressed: onFeedback == null
                    ? null
                    : (skill.feedbackAllowed
                        ? () => onFeedback!(skill.slug, true)
                        : null),
                icon: const Icon(Icons.thumb_up_outlined, size: 18),
              ),
              IconButton(
                tooltip: skill.feedbackAllowed
                    ? loc.feedbackNegativeTooltip(skill.slug)
                    : loc.feedbackNotAllowedTooltip,
                onPressed: onFeedback == null
                    ? null
                    : (skill.feedbackAllowed
                        ? () => onFeedback!(skill.slug, false)
                        : null),
                icon: const Icon(Icons.thumb_down_outlined, size: 18),
              ),
              const Spacer(),
              PopupMenuButton<String>(
                tooltip: loc.lifecycleActionsTooltip,
                onSelected: (action) =>
                    onLifecycleAction(context, action, skill),
                itemBuilder: (context) => [
                  PopupMenuItem(
                      value: 'evaluate',
                      child: Text(loc.evaluateAction)),
                  if (skill.status != 'approved' && skill.status != 'retired')
                    PopupMenuItem(
                        value: 'approve',
                        child: Text(loc.approveAction)),
                  if (skill.status == 'approved')
                    PopupMenuItem(
                        value: 'rollback', child: Text(loc.rollbackAction)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'approved' => context.simpulSuccess,
      'trial' => context.simpulInfo,
      'retired' => context.simpulMuted,
      _ => context.simpulWarn,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        status,
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }
}
