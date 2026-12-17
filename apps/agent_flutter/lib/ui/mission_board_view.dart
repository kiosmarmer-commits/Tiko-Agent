import 'dart:async';

import 'package:flutter/material.dart';

import 'package:tiko_widgets/tiko_widgets.dart';

import '../l10n/loc.dart';
import 'page_header.dart';
import 'status_icon_transition.dart';
import 'refresh_icon_button.dart';
import 'theme.dart';

/// Papan misi otonom (F21, docs/15 §13–§21): kartu misi Kanban
/// (`GET /v1/tasks` difilter judul `Misi: `), panel autopilot
/// (`GET /v1/mission/autopilot` + pause/resume), kebijakan retensi
/// (`GET /v1/mission/retention` + reset), dan aksi scan/execute.
/// Semua aksi dimiliki pemanggil via callback supaya test deterministik.
class MissionBoardView extends StatefulWidget {
  const MissionBoardView({
    super.key,
    required this.online,
    this.cards,
    this.autopilot,
    this.retention,
    this.loading = false,
    this.error,
    this.onRefresh,
    this.onScan,
    this.onExecute,
    this.onPauseResume,
    this.onRetentionReset,
    this.autoRefresh = true,
  });

  final bool online;

  /// Kartu misi; null = belum dimuat.
  final List<Map<String, dynamic>>? cards;

  /// Snapshot autopilot; null = belum dimuat / 501.
  final Map<String, dynamic>? autopilot;

  /// Kebijakan retensi + entri; null = belum dimuat / 501.
  final Map<String, dynamic>? retention;

  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;
  final Future<bool> Function()? onScan;
  final Future<bool> Function(String cardId)? onExecute;
  final Future<bool> Function(bool pause)? onPauseResume;
  final Future<bool> Function(String? key)? onRetentionReset;
  final bool autoRefresh;

  bool get _hasContent => cards != null && cards!.isNotEmpty;

  @override
  State<MissionBoardView> createState() => _MissionBoardViewState();
}

class _MissionBoardViewState extends State<MissionBoardView> {
  bool _busy = false;

  Future<void> _run(Future<bool> Function() action, String okLabel) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await action();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(
              ok ? okLabel : locOf(context).missionActionFailed)),
    );
    unawaited(Future<void>.sync(() => widget.onRefresh?.call()));
  }

  /// Buang prefix judul misi agar kartu ringkas (konvensi daemon).
  String _missionTitle(BuildContext context, String raw) {
    final prefix = locOf(context).missionTitlePrefix;
    return raw.startsWith(prefix) ? raw.substring(prefix.length) : raw;
  }

  Color _stateColor(String state) => switch (state) {
        'backlog' => Colors.blueGrey,
        'doing' => Colors.orange,
        'done' => Colors.green,
        'failed' => Colors.red,
        _ => Colors.blueGrey,
      };

  @override
  Widget build(BuildContext context) {
    final ap = widget.autopilot;
    final apEnabled = ap?['enabled'] == true;
    final apPaused = ap?['paused'] == true;
    final retentionEntries =
        (widget.retention?['entries'] as List<dynamic>? ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
    return Column(
      children: [
        PageHeader(
          title: 'Mission board',
          subtitle: !apEnabled
              ? 'Autopilot nonaktif (aktifkan via config mission_autopilot)'
              : apPaused
                  ? 'Autopilot dijeda'
                  : 'Autopilot berjalan — '
                      'tick ${ap?['ticks'] ?? 0}, eksekusi ${ap?['executed'] ?? 0}, '
                      'gagal ${ap?['failed'] ?? 0}',
          online: widget.online,
          trailing: widget.onRefresh == null
              ? null
              : RefreshIconButton(
                  tooltip: 'Muat ulang',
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
          child: RefreshIndicator(
            onRefresh: () async => await widget.onRefresh?.call(),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                if (ap != null) ...[
                  Card(
                    margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          // UI-UX (docs/109): status autopilot bertransisi.
                          StatusIconTransition(
                            statusKey: apPaused,
                            icon: apPaused
                                ? Icons.pause_circle_outline
                                : Icons.autorenew,
                            color: apPaused ? Colors.orange : Colors.green,
                            size: 24,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              locOf(context).missionAutopilotStatus(
                                !apEnabled
                                    ? locOf(context).missionAutopilotInactive
                                    : apPaused
                                        ? locOf(context).missionAutopilotPaused
                                        : locOf(context).missionAutopilotActive,
                                '${ap['scans'] ?? 0}',
                                '${ap['proposed'] ?? 0}',
                                '${ap['skipped'] ?? 0}',
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (widget.onPauseResume != null && apEnabled)
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _run(
                                      () => widget.onPauseResume!(!apPaused),
                                      apPaused
                                          ? locOf(context)
                                              .missionAutopilotResumedToast
                                          : locOf(context)
                                              .missionAutopilotPausedToast),
                              child: Text(apPaused
                                  ? locOf(context).missionResume
                                  : locOf(context).missionPause),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
                Card(
                  margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Semantics(
                                header: true,
                                child: Text(
                                    locOf(context).retentionPolicyTitle),
                              ),
                            ),
                            if (widget.onRetentionReset != null &&
                                retentionEntries.isNotEmpty)
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _run(
                                        () => widget.onRetentionReset!(null),
                                        locOf(context)
                                            .retentionPolicyResetToast),
                                child: Text(locOf(context).resetAll),
                              ),
                          ],
                        ),
                        if (widget.retention == null)
                          Text(locOf(context).unavailableLegacyDaemon,
                              style: const TextStyle(color: Colors.blueGrey)),
                        if (retentionEntries.isEmpty &&
                            widget.retention != null)
                          Text(locOf(context).retentionEmpty,
                              style: const TextStyle(color: Colors.blueGrey)),
                        for (final e in retentionEntries)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    locOf(context).retentionEntryAdded(
                                      '${e['key']}',
                                      '${e['added']}',
                                    ) +
                                    (e['notified'] == true
                                        ? locOf(context)
                                            .retentionEntryEscalated
                                        : ''),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (widget.onRetentionReset != null)
                                  IconButton(
                                    tooltip: locOf(context)
                                        .retentionResetEntryTooltip,
                                    onPressed: _busy
                                        ? null
                                        : () => _run(
                                            () => widget.onRetentionReset!(
                                                e['key'] as String),
                                            locOf(context)
                                                .retentionEntryResetToast),
                                    icon: const Icon(Icons.undo, size: 18),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                      child: Text(
                        locOf(context).missionCardsTitle,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (widget.onScan != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: TextButton.icon(
                          onPressed:
                              _busy ? null : () => _run(widget.onScan!,
                                  'Scan selesai'),
                          icon: const Icon(Icons.radar, size: 18),
                          label: Text(locOf(context).scan),
                        ),
                      ),
                  ],
                ),
                if (!widget._hasContent)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      widget.cards == null
                          ? locOf(context).missionBoardNoSnapshot
                          : locOf(context).missionBoardNoCards,
                      style: const TextStyle(color: Colors.blueGrey),
                    ),
                  ),
                for (final c in widget.cards ?? const <Map<String, dynamic>>[])
                  Card(
                    margin: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 4),
                    child: ListTile(
                      leading: Chip(
                        label: Text(
                          '${c['state'] ?? '-'}',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.white),
                        ),
                        backgroundColor: _stateColor(
                            '${c['state'] ?? ''}'),
                        visualDensity: SimpulTheme.denseControls,
                      ),
                      title: Text(
                        _missionTitle(context, c['title']?.toString() ?? ''),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: (c['result'] ?? '').toString().isEmpty
                          ? null
                          : Text(
                              '${c['result']}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                      trailing: widget.onExecute != null &&
                              (c['state'] == 'backlog' ||
                                  c['state'] == 'failed')
                          ? TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _run(
                                      () => widget.onExecute!(
                                          c['id'] as String),
                                      locOf(context).missionExecuteToast),
                              child: Text(locOf(context).workOn),
                            )
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
