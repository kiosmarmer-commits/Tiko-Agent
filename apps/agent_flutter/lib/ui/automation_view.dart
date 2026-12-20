import 'dart:async';
import 'refresh_icon_button.dart';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import '../l10n/generated/app_localizations.dart';
import '../ui/theme.dart';
import 'result_snack.dart';
import 'page_header.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// Automation / Cron CRUD (GUI-P1-09): kelola cron job scheduler durabel
/// via REST `GET/POST /v1/jobs`, `PATCH/DELETE /v1/jobs/:id`,
/// `POST /v1/jobs/:id/run`. Job disimpan di `jobs.json` oleh daemon dan
/// dieksekusi scheduler internal (tick ~20s) — konsisten dengan tool
/// `schedule_job`/`cancel_job`.
class AutomationPage extends StatefulWidget {
  const AutomationPage({
    super.key,
    required this.snapshot,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.surfaceSection,
    this.onCreate,
    this.onUpdate,
    this.onDelete,
    this.onRunNow,
    this.onReplayDeadLetter,
    this.onDiscardDeadLetter,
  });

  final JobsSnapshot? snapshot;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;

  /// Hermes S8: seksi surface A2UI dinamis yang dirender di atas konten.
  final Widget? surfaceSection;

  /// Body create: cron + prompt (wajib), channel/user_key/missed_policy/
  /// timezone (opsional). Melempar ApiError bila ditolak daemon (400).
  final Future<void> Function(Map<String, dynamic> body)? onCreate;

  /// PATCH parsial (enabled/prompt/cron/...); mengembalikan job terbaru.
  final Future<void> Function(String id, Map<String, dynamic> body)? onUpdate;

  /// false bila id asing.
  final Future<bool> Function(String id)? onDelete;

  /// null bila id asing atau job sedang delivery-pending.
  final Future<JobInfo?> Function(String id)? onRunNow;

  final Future<void> Function(String id)? onReplayDeadLetter;
  final Future<void> Function(String id)? onDiscardDeadLetter;

  @override
  State<AutomationPage> createState() => _AutomationPageState();
}

class _AutomationPageState extends State<AutomationPage> {
  String? _busyId;

  Future<void> _runAction(
    Future<void> Function() action,
    String failureLabel,
  ) async {
    try {
      await action();
    } catch (error) {
      if (mounted) {
        showResultSnack(
          context,
          '$failureLabel: $error',
          actionLabel: locOf(context).retry,
          onAction: () => unawaited(_runAction(action, failureLabel)),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Widget _deadLettersSection(BuildContext context) {
    final snapshot = widget.snapshot;
    if (snapshot == null) return const SizedBox.shrink();
    final loc = locOf(context);
    final items = snapshot.deadLetters;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            loc.deadLetterTitle,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: context.simpulMuted,
            ),
          ),
        ),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              loc.deadLetterEmpty,
              style: TextStyle(color: context.simpulMuted, fontSize: 12),
            ),
          )
        else
          for (final item in items)
            _DeadLetterCard(
              item: item,
              busy: _busyId == item.jobId,
              onReplay: widget.onReplayDeadLetter == null
                  ? null
                  : () => _confirmDeadLetterAction(context, item, true),
              onDiscard: widget.onDiscardDeadLetter == null
                  ? null
                  : () => _confirmDeadLetterAction(context, item, false),
            ),
      ],
    );
  }

  Future<void> _confirmDeadLetterAction(
    BuildContext context,
    DeadLetterInfo item,
    bool replay,
  ) async {
    final loc = locOf(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          replay ? loc.deadLetterReplayTitle : loc.deadLetterDiscardTitle,
        ),
        content: Text(
          replay ? loc.deadLetterReplayBody : loc.deadLetterDiscardBody,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(replay ? loc.deadLetterReplay : loc.deadLetterDiscard),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final action = replay
        ? widget.onReplayDeadLetter
        : widget.onDiscardDeadLetter;
    if (action == null) return;
    await _runAction(() async {
      setState(() => _busyId = item.jobId);
      await action(item.jobId);
      await widget.onRefresh?.call();
      if (context.mounted) {
        showStatusSnack(
          context,
          ok: true,
          message: loc.deadLetterDone,
        );
      }
    }, loc.deadLetterActionFailed);
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final snapshot = widget.snapshot;
    final activeCount = snapshot?.jobs.where((j) => j.enabled).length ?? 0;
    return Column(
      children: [
        PageHeader(
          title: loc.automationTitle,
          subtitle: snapshot == null
              ? loc.automationSubtitleEmpty
              : loc.automationSubtitle(snapshot.jobs.length, activeCount),
          online: widget.online,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.onCreate != null && widget.online)
                IconButton(
                  tooltip: loc.createJobTooltip,
                  onPressed: () => _showCreateDialog(context),
                  icon: const Icon(Icons.add_outlined),
                ),
              if (widget.onRefresh != null)
                RefreshIconButton(
                  tooltip: loc.reloadTooltip,
                  onPressed: widget.onRefresh,
                  refreshing: widget.loading,
                ),
            ],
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
        Expanded(
          child: snapshot == null
              ? StatusViews.empty(context, message: loc.noJobsData)
              : snapshot.jobs.isEmpty
              ? ListView(
                  children: [
                    _GuideCard(
                      child: Text(
                        loc.jobsEmptyGuide,
                        style: TextStyle(
                          color: context.simpulMuted,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    _deadLettersSection(context),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    _GuideCard(
                      child: Text(
                        loc.jobsGuide,
                        style: TextStyle(
                          color: context.simpulMuted,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    ...snapshot.jobs.map(
                      (j) => _JobCard(
                        job: j,
                        busy: _busyId == j.id,
                        onToggle: widget.onUpdate == null
                            ? null
                            : (enabled) => _runAction(() async {
                                setState(() => _busyId = j.id);
                                await widget.onUpdate!(j.id, {
                                  'enabled': enabled,
                                });
                                await widget.onRefresh?.call();
                              }, loc.jobToggleFailed),
                        onDelete: widget.onDelete == null
                            ? null
                            : () => _confirmDelete(context, j),
                        onRunNow: widget.onRunNow == null
                            ? null
                            : () => _runAction(() async {
                                setState(() => _busyId = j.id);
                                final result = await widget.onRunNow!(j.id);
                                if (result == null) {
                                  throw StateError(loc.jobNotFoundPending);
                                }
                                await widget.onRefresh?.call();
                              }, loc.jobTriggerFailed),
                      ),
                    ),
                    _deadLettersSection(context),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _showCreateDialog(BuildContext context) async {
    final loc = locOf(context);
    final cronController = TextEditingController();
    final promptController = TextEditingController();
    final channelController = TextEditingController(text: 'http');
    final timezoneController = TextEditingController(text: 'UTC');
    final formKey = GlobalKey<FormState>();
    final created = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(loc.createJobTitle),
        content: Form(
          key: formKey,
          child: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: cronController,
                  decoration: InputDecoration(
                    labelText: loc.cronLabel,
                    hintText: '*/5 * * * *',
                  ),
                  validator: (value) => value == null || value.trim().length < 9
                      ? loc.cronInvalid
                      : null,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: promptController,
                  maxLines: 3,
                  maxLength: 10000,
                  decoration: InputDecoration(
                    labelText: loc.promptLabel,
                    hintText: loc.promptHint,
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? loc.promptRequired
                      : null,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: channelController,
                  decoration: InputDecoration(labelText: loc.channelLabel),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? loc.channelRequired
                      : null,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: timezoneController,
                  decoration: InputDecoration(
                    labelText: loc.timezoneLabel,
                    hintText: 'Asia/Jakarta',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() != true) return;
              Navigator.of(context, rootNavigator: true).pop({
                'cron': cronController.text.trim(),
                'prompt': promptController.text.trim(),
                'channel': channelController.text.trim(),
                'timezone': timezoneController.text.trim().isEmpty
                    ? 'UTC'
                    : timezoneController.text.trim(),
              });
            },
            child: Text(loc.createButton),
          ),
        ],
      ),
    );
    if (created == null || widget.onCreate == null) return;
    await _runAction(() async {
      await widget.onCreate!(created);
      await widget.onRefresh?.call();
    }, loc.jobCreateFailed);
  }

  Future<void> _confirmDelete(BuildContext context, JobInfo job) async {
    final loc = locOf(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(loc.deleteJobTitle),
        content: Text(loc.deleteJobBody(job.id)),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(context, rootNavigator: true).pop(false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context, rootNavigator: true).pop(true),
            child: Text(loc.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || widget.onDelete == null) return;
    await _runAction(() async {
      final ok = await widget.onDelete!(job.id);
      if (!ok) throw StateError(loc.jobNotFound);
      await widget.onRefresh?.call();
    }, loc.jobDeleteFailed);
  }
}

class _DeadLetterCard extends StatelessWidget {
  const _DeadLetterCard({
    required this.item,
    this.busy = false,
    this.onReplay,
    this.onDiscard,
  });

  final DeadLetterInfo item;
  final bool busy;
  final VoidCallback? onReplay;
  final VoidCallback? onDiscard;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      color: context.simpulPanel,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
        side: BorderSide(color: context.simpulBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        title: Text(
          item.prompt,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${item.jobId} · ${item.runId} · ${item.channel} · ${item.at}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: context.simpulMuted, fontSize: 12),
        ),
        children: [
          if (item.error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                item.error,
                style: TextStyle(color: context.simpulDanger, fontSize: 12),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(item.text, maxLines: 8, overflow: TextOverflow.ellipsis),
          ),
          if (onReplay != null || onDiscard != null)
            Wrap(
              spacing: 6,
              children: [
                if (onReplay != null)
                  TextButton.icon(
                    onPressed: busy ? null : onReplay,
                    icon: const Icon(Icons.replay_outlined, size: 18),
                    label: Text(loc.deadLetterReplay),
                  ),
                if (onDiscard != null)
                  TextButton.icon(
                    onPressed: busy ? null : onDiscard,
                    icon: Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: context.simpulDanger,
                    ),
                    label: Text(
                      loc.deadLetterDiscard,
                      style: TextStyle(color: context.simpulDanger),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
        border: Border.all(color: context.simpulBorder),
      ),
      child: child,
    );
  }
}

class _JobCard extends StatelessWidget {
  const _JobCard({
    required this.job,
    this.busy = false,
    this.onToggle,
    this.onDelete,
    this.onRunNow,
  });

  final JobInfo job;
  final bool busy;
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onDelete;
  final VoidCallback? onRunNow;

  String _formatTime(String iso, AppLocalizations loc) {
    final parsed = DateTime.tryParse(iso)?.toUtc();
    if (parsed == null) return iso.isEmpty ? '-' : iso;
    final duration = parsed.difference(DateTime.now().toUtc());
    if (duration.inSeconds < 0) {
      final ago = -duration;
      return loc.missedAgo(_formatDuration(ago, loc));
    }
    return loc.withinDuration(_formatDuration(duration, loc));
  }

  String _formatDuration(Duration duration, AppLocalizations loc) {
    if (duration.inDays > 0) return loc.durDays(duration.inDays);
    if (duration.inHours > 0) {
      return loc.durHours(duration.inHours, duration.inMinutes % 60);
    }
    if (duration.inMinutes > 0) return loc.durMinutes(duration.inMinutes);
    return loc.durSeconds(duration.inSeconds);
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final enabledColor = job.enabled
        ? context.simpulSuccess
        : context.simpulMuted;
    final deliveryColor = switch (job.deliveryState) {
      'delivered' => context.simpulSuccess,
      'pending' => context.simpulWarn,
      'failed' => context.simpulDanger,
      _ => context.simpulMuted,
    };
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
          Row(
            children: [
              const Icon(Icons.schedule_outlined, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    job.prompt,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
              if (onToggle != null)
                Switch(value: job.enabled, onChanged: busy ? null : onToggle),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'cron ${job.cron} \u00b7 ${job.timezone} \u00b7 missed ${job.missedPolicy}',
            style: TextStyle(color: context.simpulMuted, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(
            'channel ${job.channel} \u00b7 user ${job.userKey}',
            style: TextStyle(color: context.simpulMuted, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(
            'next ${_formatTime(job.nextRun, loc)}'
            '${job.lastRun == null ? '' : ' ${loc.lastRunAt(_formatTime(job.lastRun!, loc))}'}',
            style: TextStyle(color: context.simpulMuted, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: enabledColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  job.enabled ? 'ON' : 'OFF',
                  style: TextStyle(
                    color: enabledColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: deliveryColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  locOf(context).deliveryStateLabel(job.deliveryState),
                  style: TextStyle(
                    color: deliveryColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (onRunNow != null)
                TextButton.icon(
                  onPressed: busy ? null : onRunNow,
                  icon: const Icon(Icons.play_arrow_outlined, size: 18),
                  label: Text(locOf(context).runNow),
                ),
              const Spacer(),
              if (onDelete != null)
                TextButton.icon(
                  onPressed: busy ? null : onDelete,
                  icon: Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: context.simpulDanger,
                  ),
                  label: Text(
                    loc.delete,
                    style: TextStyle(color: context.simpulDanger),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
