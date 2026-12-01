import 'dart:async';

import 'package:flutter/material.dart';

import 'package:tiko_widgets/tiko_widgets.dart';

import 'page_header.dart';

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
      SnackBar(content: Text(ok ? okLabel : 'Aksi gagal — lihat log daemon')),
    );
    unawaited(Future<void>.sync(() => widget.onRefresh?.call()));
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
              : IconButton(
                  tooltip: 'Muat ulang',
                  onPressed: widget.onRefresh,
                  icon: const Icon(Icons.refresh),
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
                          Icon(
                            apPaused
                                ? Icons.pause_circle_outline
                                : Icons.autorenew,
                            color: apPaused ? Colors.orange : Colors.green,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Autopilot: '
                              '${!apEnabled ? 'nonaktif' : apPaused ? 'dijeda' : 'aktif'}'
                              ' — scan ${ap?['scans'] ?? 0}, '
                              'usul ${ap?['proposed'] ?? 0}, '
                              'lewati ${ap?['skipped'] ?? 0}',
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
                                          ? 'Autopilot dilanjutkan'
                                          : 'Autopilot dijeda'),
                              child: Text(apPaused ? 'Lanjut' : 'Jeda'),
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
                            const Expanded(
                              child: Text('Kebijakan retensi (anti-churn)'),
                            ),
                            if (widget.onRetentionReset != null &&
                                retentionEntries.isNotEmpty)
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _run(
                                        () => widget.onRetentionReset!(null),
                                        'Kebijakan retensi direset'),
                                child: const Text('Reset semua'),
                              ),
                          ],
                        ),
                        if (widget.retention == null)
                          const Text('Belum tersedia (daemon lama?)',
                              style: TextStyle(color: Colors.blueGrey)),
                        if (retentionEntries.isEmpty &&
                            widget.retention != null)
                          const Text(
                              'Tidak ada entri — belum ada sinyal yang dibatasi.',
                              style: TextStyle(color: Colors.blueGrey)),
                        for (final e in retentionEntries)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${e['key']} — added ${e['added']}'
                                    '${e['notified'] == true ? ' (tereskalasi)' : ''}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (widget.onRetentionReset != null)
                                  IconButton(
                                    tooltip: 'Reset entri ini',
                                    onPressed: _busy
                                        ? null
                                        : () => _run(
                                            () => widget.onRetentionReset!(
                                                e['key'] as String),
                                            'Entri direset'),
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
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 12, 8, 4),
                      child: Text(
                        'Kartu misi',
                        style: TextStyle(fontWeight: FontWeight.bold),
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
                          label: const Text('Scan'),
                        ),
                      ),
                  ],
                ),
                if (!widget._hasContent)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      widget.cards == null
                          ? 'Belum ada snapshot — tekan muat ulang.'
                          : 'Belum ada kartu misi. Jalankan scan atau aktifkan autopilot.',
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
                        visualDensity: VisualDensity.compact,
                      ),
                      title: Text(
                        '${c['title'] ?? ''}'
                                .startsWith('Misi: ')
                            ? ('${c['title']}'.substring('Misi: '.length))
                            : '${c['title'] ?? ''}',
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
                                      'Eksekusi misi dimulai — pantau di kartu'),
                              child: const Text('Kerjakan'),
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
