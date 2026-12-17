import 'package:flutter/material.dart';
import 'refresh_icon_button.dart';

import '../l10n/loc.dart';
import 'page_header.dart';
import 'status_icon_transition.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// Papan Swarm (lintas proses): render `GET /v1/swarm/snapshot` — snapshot
/// persist run orkestra tim (`data/swarm/snapshot.json`) sehingga GUI dapat
/// memantau run dari proses daemon terpisah. Read-only; pembatalan tetap di
/// Mission Control (`/v1/teams/runs/cancel`).
class SwarmBoardView extends StatelessWidget {
  const SwarmBoardView({
    super.key,
    required this.online,
    this.snapshot,
    this.loading = false,
    this.error,
    this.onRefresh,
  });

  final bool online;

  /// Snapshot JSON dari endpoint; null = belum dimuat / belum ada run.
  final Map<String, dynamic>? snapshot;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;

  List<Map<String, dynamic>> get _runs {
    final raw = snapshot?['runs'];
    if (raw is List) {
      return [for (final r in raw) if (r is Map<String, dynamic>) r];
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final runs = _runs;
    return Column(
      children: [
        PageHeader(
          title: loc.swarmBoardTitle,
          subtitle: loc.swarmBoardSubtitle(runs.length),
          online: online,
          trailing: RefreshIconButton(
                  tooltip: loc.reloadTooltip,
                  onPressed: onRefresh,
                  refreshing: loading,
                ),
        ),
        if (loading) StatusViews.loadingBanner(context),
        if (error != null)
          StatusViews.errorBanner(
            context,
            error!,
            onRetry: onRefresh,
          ),
        Expanded(
          child: snapshot == null
              ? StatusViews.empty(context, message: loc.swarmBoardEmptyLoading)
              : runs.isEmpty
                  ? StatusViews.empty(context, message: loc.swarmBoardEmpty)
                  : RefreshIndicator(
                      onRefresh: () async => await onRefresh?.call(),
                      child: ListView(
                        padding: const EdgeInsets.only(bottom: 16),
                        children: [
                          for (final run in runs) _SwarmRunCard(run: run),
                        ],
                      ),
                    ),
        ),
      ],
    );
  }
}

Color _statusColor(BuildContext context, String status) {
  final scheme = Theme.of(context).colorScheme;
  switch (status) {
    case 'running':
      return scheme.primary;
    case 'planning':
    case 'cancelling':
      return Colors.orange.shade700;
    case 'ok':
    case 'finished':
      return Colors.green.shade700;
    case 'failed':
      return scheme.error;
    default:
      return scheme.outline;
  }
}

IconData _statusIcon(String status) {
  switch (status) {
    case 'running':
      return Icons.play_circle_outline;
    case 'planning':
      return Icons.route_outlined;
    case 'cancelling':
    case 'cancelled':
      return Icons.stop_circle_outlined;
    case 'ok':
    case 'finished':
      return Icons.check_circle_outline;
    case 'failed':
      return Icons.error_outline;
    default:
      return Icons.pending_outlined;
  }
}

class _SwarmRunCard extends StatelessWidget {
  const _SwarmRunCard({required this.run});

  final Map<String, dynamic> run;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final status = '${run['status'] ?? 'planning'}';
    final nodes = [
      for (final n in (run['nodes'] as List? ?? const []))
        if (n is Map<String, dynamic>) n,
    ];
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
                StatusIconTransition(
                  statusKey: status,
                  icon: _statusIcon(status),
                  color: _statusColor(context, status),
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      '${run['goal'] ?? '-'}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _statusLabel(context, status),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: _statusColor(context, status),
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'run ${run['run_id'] ?? '-'} · team ${run['team_id'] ?? '-'} · '
              '${loc.swarmBoardNodeCount(nodes.length)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (nodes.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final node in nodes)
                _SwarmNodeTile(node: node),
            ],
          ],
        ),
      ),
    );
  }
}

String _statusLabel(BuildContext context, String status) {
  final loc = locOf(context);
  switch (status) {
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
      return status.toUpperCase();
  }
}

class _SwarmNodeTile extends StatelessWidget {
  const _SwarmNodeTile({required this.node});

  final Map<String, dynamic> node;

  @override
  Widget build(BuildContext context) {
    final status = '${node['status'] ?? 'pending'}';
    final error = node['error'];
    final outputTail = node['output_tail'];
    // Snapshot produksi memakai kunci `agent`; terima `agent_id` juga
    // (kompatibel fixture lama).
    final agent = node['agent'] ?? node['agent_id'];
    final currentTool = node['current_tool'];
    final currentPhase = node['current_phase'];
    final running = status == 'running';
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // UI-UX (docs/109): ganti status antar-poll bertransisi, bukan lompat.
          StatusIconTransition(
            statusKey: status,
            icon: _statusIcon(status),
            color: _statusColor(context, status),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${node['id'] ?? '-'}'
                  '${agent is String && agent.isNotEmpty ? ' · $agent' : ''}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (running &&
                    currentTool is String &&
                    currentTool.isNotEmpty)
                  Text(
                    '⚙ $currentTool',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                if (running &&
                    currentPhase is String &&
                    currentPhase.isNotEmpty)
                  Text(
                    currentPhase,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                  ),
                if (error is String && error.isNotEmpty)
                  Text(
                    error,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                if (outputTail is String && outputTail.isNotEmpty)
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
