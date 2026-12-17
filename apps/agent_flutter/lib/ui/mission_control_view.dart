import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import 'page_header.dart';
import 'refresh_icon_button.dart';
import 'theme.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// Daftar state run/node yang dianggap aktif (boleh dibatalkan).
const _activeNodeStates = {'running', 'pending'};

String _statusLabel(BuildContext context, String s) {
  final loc = locOf(context);
  switch (s) {
    case 'planning':
      return loc.statePlanning;
    case 'running':
      return loc.stateRunning;
    case 'cancelling':
      return loc.stateCancelling;
    case 'cancelled':
      return loc.stateCancelled;
    case 'finished':
      return loc.stateFinished;
    case 'failed':
      return loc.stateFailed;
    case 'ok':
      return loc.stateOk;
    case 'pending':
      return loc.statePending;
    default:
      return s.toUpperCase();
  }
}

Color _statusColor(BuildContext context, String s) {
  final scheme = Theme.of(context).colorScheme;
  switch (s) {
    case 'ok':
    case 'finished':
      return Colors.green.shade700;
    case 'failed':
      return scheme.error;
    case 'cancelled':
    case 'cancelling':
      return Colors.orange.shade700;
    case 'running':
      return scheme.primary;
    default:
      return scheme.outline;
  }
}

/// Mission Control (Hermes S16): dashboard live run orkestra bot tim.
/// Polling `GET /v1/teams/runs/live` + tombol Stop per-run
/// (`POST /v1/teams/runs/cancel` — kooperatif). Pemantauannesia polling
/// dimiliki pemanggil via [autoRefresh] supaya test deterministik.
class MissionControlView extends StatefulWidget {
  const MissionControlView({
    super.key,
    required this.online,
    this.runs,
    this.loading = false,
    this.error,
    this.onRefresh,
    this.onCancelRun,
    this.autoRefresh = true,
    this.reports = const [],
  });

  final bool online;

  /// Snapshot live run; null = belum dimuat.
  final List<Map<String, dynamic>>? runs;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;
  final Future<bool> Function(String runId)? onCancelRun;
  final bool autoRefresh;

  /// docs/60 — laporan otonom (`report.ready`) terbaru dari feed event;
  /// type+timestamp saja (RuntimeEvent tanpa data), ditampilkan jujur.
  final List<RuntimeEvent> reports;

  bool get _hasContent => runs != null && runs!.isNotEmpty;

  @override
  State<MissionControlView> createState() => _MissionControlViewState();
}

class _MissionControlViewState extends State<MissionControlView> {
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    if (widget.autoRefresh) {
      _poll = Timer.periodic(const Duration(seconds: 4), (_) {
        if (mounted) widget.onRefresh?.call();
      });
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _cancel(String runId) async {
    final loc = locOf(context);
    final ok = await widget.onCancelRun?.call(runId) ?? false;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? loc.stopSignalSent(runId) : loc.missionRunNotFound(runId),
        ),
      ),
    );
    unawaited(widget.onRefresh?.call());
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final runs = widget.runs;
    final active = runs?.where(_isActiveRun).length ?? 0;
    final title = active > 0
        ? loc.missionTitleActive(active)
        : loc.missionTitleIdle;
    return Column(
      children: [
        PageHeader(
          title: 'Mission Control',
          subtitle: title,
          online: widget.online,
          trailing: widget.onRefresh == null
              ? null
              : RefreshIconButton(
                  tooltip: loc.reloadTooltip,
                  onPressed: widget.onRefresh,
                  refreshing: widget.loading,
                ),
        ),
        if (widget.loading) StatusViews.loadingBanner(context),
        if (widget.error != null)
          StatusViews.errorBanner(
            context,
            widget.error!,
            onRetry: widget.onRefresh,
          ),
        Expanded(
          child: !widget._hasContent
              ? StatusViews.empty(
                  context,
                  message: widget.runs == null
                      ? loc.missionEmptySnapshot
                      : loc.noTeamRunsRecorded,
                )
              : RefreshIndicator(
                  onRefresh: () async => await widget.onRefresh?.call(),
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 16),
                    children: [
                      if (widget.reports.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                          child: Tooltip(
                            message: loc.tooltipMissionReports,
                            child: Text(
                              loc.missionReportsTitle,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                        for (final report in widget.reports.take(10))
                          ListTile(
                            key: Key('mission-report-${report.at}'),
                            dense: true,
                            leading: const Icon(Icons.description_outlined),
                            title: Text(loc.missionReportItem(report.at)),
                          ),
                      ],
                      for (final run in runs!)
                        _RunCard(run: run, onCancel: _cancel),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  static bool _isActiveRun(Map<String, dynamic> run) {
    final status = run['status'] as String? ?? '';
    if (status == 'running' || status == 'cancelling' || status == 'planning') {
      return true;
    }
    final nodes = run['nodes'] as List<dynamic>? ?? const [];
    return nodes.any(
      (n) =>
          n is Map && _activeNodeStates.contains(n['status'] as String? ?? ''),
    );
  }
}

class _RunCard extends StatelessWidget {
  const _RunCard({required this.run, required this.onCancel});

  final Map<String, dynamic> run;
  final Future<void> Function(String runId) onCancel;

  bool get _runActive {
    final status = run['status'] as String? ?? '';
    return status == 'running' ||
        status == 'cancelling' ||
        status == 'planning';
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final runId = run['run_id'] as String? ?? '?';
    final status = run['status'] as String? ?? '';
    final nodes = (run['nodes'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((n) => Map<String, dynamic>.from(n))
        .toList();
    final doneCount = nodes
        .where((n) => n['status'] == 'ok' || n['status'] == 'failed')
        .length;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          run['goal'] as String? ?? '(tanpa tujuan)',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'run_id $runId \u00b7 tim ${run['team_id'] ?? 'adhoc'}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _StatusChip(status: status),
              ],
            ),
            if (nodes.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                loc.progressLine(doneCount, nodes.length),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 6),
              for (final node in nodes) _NodeTile(node: node),
            ],
            if (_runActive) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: Tooltip(
                  message: loc.stopTooltip,
                  child: OutlinedButton.icon(
                    onPressed: status == 'cancelling'
                        ? null
                        : () => onCancel(runId),
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: Text(loc.stopTurn),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    // UI-UX (docs/109): warna pill status melunak via AnimatedContainer
    // saat polling mengubah status (bukan lompat).
    return AnimatedContainer(
      duration:
          prefersReducedMotion(context) ? Duration.zero : TikoMotion.durationSm,
      curve: TikoMotion.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: _statusColor(context, status).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (status == 'running' || status == 'planning') ...[
            SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                color: _statusColor(context, status),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            _statusLabel(context, status),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: _statusColor(context, status),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _NodeTile extends StatelessWidget {
  const _NodeTile({required this.node});

  final Map<String, dynamic> node;

  String _duration() {
    final started = DateTime.tryParse(node['started_at'] as String? ?? '');
    final finished = DateTime.tryParse(node['finished_at'] as String? ?? '');
    if (started == null || finished == null) return '';
    final ms = finished.difference(started).inMilliseconds;
    return ms >= 1000 ? ' ${(ms / 1000).toStringAsFixed(1)}s' : ' ${ms}ms';
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final status = node['status'] as String? ?? 'pending';
    final outputTail = node['output_tail'] as String?;
    final error = node['error'] as String?;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            switch (status) {
              'ok' => Icons.check_circle_outlined,
              'failed' => Icons.cancel,
              'running' => Icons.autorenew,
              'cancelled' => Icons.stop_circle_outlined,
              _ => Icons.radio_button_unchecked,
            },
            size: 16,
            color: _statusColor(context, status),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${node['id']} \u00b7 ${node['agent'] is String && (node['agent'] as String).isNotEmpty ? node['agent'] : loc.withoutAgent}'
                  '${_duration()}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                if (error != null && error.isNotEmpty)
                  Text(
                    error,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (outputTail != null && outputTail.isNotEmpty)
                  Text(
                    outputTail,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
