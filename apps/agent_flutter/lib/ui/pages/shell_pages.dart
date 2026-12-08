import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:tiko_widgets/tiko_widgets.dart';

import '../../app/app_routes.dart';
import '../../app/route_labels.dart';
import '../../data/models.dart';
import '../../daemon/desktop_daemon.dart';
import '../../l10n/loc.dart';
import '../page_header.dart';
import '../session_history_view.dart';
import '../theme.dart';
import '../uiux_studio.dart';

// ——— Halaman shell (approvals, sessions, more) ———

// ——— Approvals ———
/// UIUX-41: halaman approval kini stateful — mendukung shortcut keyboard
/// (Y/N untuk approval teratas), long-press kartu untuk "selalu izinkan
/// tool ini di sesi ini" (auto-approve request berikutnya tool yang sama,
/// scope sesi aplikasi), dan tooltip terlokalisasi.
class ApprovalsPage extends StatefulWidget {
  const ApprovalsPage({
    super.key,
    required this.approvals,
    required this.online,
    required this.loading,
    required this.onRefresh,
    required this.onDecide,
  });

  final List<ApprovalSummary> approvals;
  final bool online;
  final bool loading;
  final Future<void> Function() onRefresh;
  final Future<void> Function(String id, bool approve) onDecide;

  @override
  State<ApprovalsPage> createState() => _ApprovalsPageState();
}

class _ApprovalsPageState extends State<ApprovalsPage> {
  /// UIUX-41: tool yang diizinkan otomatis untuk sesi ini + id request yang
  /// sudah diputuskan secara otomatis (guard anti dobel-decide).
  final Set<String> _sessionAllowedTools = {};
  final Set<String> _autoDecided = {};

  @override
  void initState() {
    super.initState();
    _autoDecideAllowed();
  }

  @override
  void didUpdateWidget(covariant ApprovalsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _autoDecideAllowed();
  }

  /// Approve otomatis semua pending request yang tool-nya ada di izin sesi.
  void _autoDecideAllowed() {
    for (final a in widget.approvals) {
      if (!a.isPending) continue;
      if (!_sessionAllowedTools.contains(a.tool)) continue;
      if (!_autoDecided.add(a.id)) continue;
      scheduleMicrotask(() => unawaited(widget.onDecide(a.id, true)));
    }
  }

  void _allowToolForSession(ApprovalSummary a) {
    final labels = UiuxLabels.of(context);
    setState(() => _sessionAllowedTools.add(a.tool));
    if (_autoDecided.add(a.id)) {
      scheduleMicrotask(() => unawaited(widget.onDecide(a.id, true)));
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(labels.sessionAllowApplied(a.tool)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// Shortcut keyboard: putuskan approval pending TERATAS.
  void _decideFirstPending(bool approve) {
    for (final a in widget.approvals) {
      if (a.isPending) {
        unawaited(widget.onDecide(a.id, approve));
        return;
      }
    }
  }

  /// Long-press kartu: aksi per-request, termasuk izin per tool untuk
  /// sesi ini (pola "don't ask again" produk chat AI modern).
  Future<void> _showSessionActions(ApprovalSummary a) async {
    final labels = UiuxLabels.of(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                a.tool,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                ),
              ),
            ),
            ListTile(
              key: const Key('opt-approval-always-allow'),
              leading: const Icon(Icons.verified_user_outlined),
              title: Text(labels.alwaysAllowSession(a.tool)),
              subtitle: Text(
                labels.approvalKeysHint,
                style: const TextStyle(fontSize: 11),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                _allowToolForSession(a);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final pending = widget.approvals.where((a) => a.isPending).toList();
    final rest = widget.approvals.where((a) => !a.isPending).toList();
    return Column(
      children: [
        PageHeader(
          title: loc.approvalsCard,
          subtitle: loc.pendingCountSubtitle(pending.length),
          online: widget.online,
          trailing: IconButton(
            tooltip: loc.reloadTooltip,
            onPressed: widget.onRefresh,
            icon: const Icon(Icons.refresh),
          ),
        ),
        Expanded(
          child: widget.loading
              ? StatusViews.skeletonList(context, rows: 6, rowHeight: 60)
              : CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.keyY): () =>
                        _decideFirstPending(true),
                    const SingleActivator(LogicalKeyboardKey.keyN): () =>
                        _decideFirstPending(false),
                  },
                  child: Focus(
                    autofocus: true,
                    child: ListView(
                      padding: const EdgeInsets.all(12),
                      children: [
                        if (pending.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              loc.noApprovalRequests,
                              style: TextStyle(color: context.simpulMuted),
                            ),
                          ),
                        ...pending.map(
                          (a) => Card(
                            color: context.simpulPanel,
                            child: ListTile(
                              title: Text(
                                '${a.tool} · ${a.risk}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                '${a.id}\n${a.args}\n${a.createdAt}',
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                              ),
                              isThreeLine: true,
                              onLongPress: () => unawaited(_showSessionActions(a)),
                              trailing: Wrap(
                                spacing: 2,
                                children: [
                                  IconButton(
                                    tooltip: loc.allow,
                                    onPressed: () => widget.onDecide(a.id, true),
                                    icon: Icon(
                                      Icons.check_circle,
                                      color: context.simpulAccent,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: loc.deny,
                                    onPressed: () => widget.onDecide(a.id, false),
                                    icon: Icon(
                                      Icons.cancel,
                                      color: context.simpulDanger,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (rest.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                            child: Text(
                              loc.historySection,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          ...rest
                              .take(30)
                              .map(
                                (a) => ListTile(
                                  dense: true,
                                  title: Text(
                                    '${a.state} · ${a.tool}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${a.id} · ${a.actor}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                        ],
                      ],
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

// ——— Sessions ———
class SessionsPage extends StatelessWidget {
  const SessionsPage({
    super.key,
    required this.sessions,
    required this.current,
    required this.online,
    required this.loading,
    required this.error,
    required this.onRefresh,
    required this.onNewChat,
    required this.onSelect,
    required this.onRename,
    required this.onDelete,
    required this.onTogglePin,
    required this.onToggleArchive,
    required this.onDuplicate,
    required this.onExport,
    this.onCompact,
    required this.onBulkDelete,
    this.onSearchMessages,
  });

  final List<SessionSummary> sessions;
  final String current;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function() onRefresh;
  final VoidCallback onNewChat;
  final void Function(String id) onSelect;
  final Future<void> Function(String id, String title) onRename;
  final Future<void> Function(String id) onDelete;
  final Future<void> Function(String id, bool pinned) onTogglePin;
  final Future<void> Function(String id, bool archived) onToggleArchive;
  final Future<void> Function(String id) onDuplicate;
  final Future<void> Function(String id, String format) onExport;
  final Future<void> Function(String id)? onCompact;
  final Future<void> Function(List<String> ids) onBulkDelete;
  final Future<List<Map<String, dynamic>>> Function(
    String query, {
    required int limit,
  })?
  onSearchMessages;

  @override
  Widget build(BuildContext context) {
    return SessionHistoryView(
      sessions: sessions,
      current: current,
      online: online,
      loading: loading,
      error: error,
      onRefresh: onRefresh,
      onNewChat: onNewChat,
      onSelect: onSelect,
      onRename: onRename,
      onDelete: onDelete,
      onTogglePin: onTogglePin,
      onToggleArchive: onToggleArchive,
      onDuplicate: onDuplicate,
      onExport: onExport,
      onCompact: onCompact,
      onBulkDelete: onBulkDelete,
      onSearchMessages: onSearchMessages,
    );
  }
}

// ——— Settings ———
/// Shows the self-contained desktop daemon bootstrap state (Hermes-parity):
/// which daemon the app is using, its home directory and log location.
class DaemonStatusCard extends StatelessWidget {
  const DaemonStatusCard({super.key});

  @override
  Widget build(BuildContext context) {
    final c = DesktopDaemon.lastConnection;
    final loc = locOf(context);
    final String modeText;
    final String detail;
    if (c == null) {
      modeText = 'manual';
      detail = loc.daemonManualDetail;
    } else if (c.mode == 'reuse') {
      modeText = loc.daemonReused;
      detail = loc.daemonReusedDetail(c.baseUrl, c.home ?? '');
    } else if (c.mode == 'started') {
      modeText = loc.daemonSpawned;
      detail = loc.daemonSpawnedDetail('${c.pid}', c.home ?? '', c.logPath ?? '');
    } else {
      modeText = c.mode;
      detail = c.home ?? '';
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.simpulPanel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.simpulBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            loc.daemonLabel(modeText),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            style: TextStyle(color: context.simpulMuted, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class MorePage extends StatefulWidget {
  const MorePage({
    super.key,
    required this.entries,
    required this.onOpenRoute,
    required this.pendingApprovals,
    required this.approvalsLoaded,
    required this.approvalStatusUnavailable,
    required this.online,
  });

  final List<AppRouteInfo> entries;
  final ValueChanged<AppRoute> onOpenRoute;
  final int pendingApprovals;
  final bool approvalsLoaded;
  final bool approvalStatusUnavailable;
  final bool online;

  @override
  State<MorePage> createState() => _MorePageState();
}

class _MorePageState extends State<MorePage> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  static const _sectionOrder = [
    'Workspace',
    'Agents',
    'Knowledge',
    'Connections',
    'Control',
    'Settings',
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final menuEntries = widget.entries
        .where((entry) => !entry.primaryOnMobile)
        .where(
          (entry) =>
              _query.isEmpty ||
              routeLabel(loc, entry.route).toLowerCase().contains(_query),
        )
        .toList();
    return Column(
      children: [
        PageHeader(
          title: loc.moreTitle,
          subtitle: loc.moreSubtitle,
          online: widget.online,
        ),
        if (widget.approvalStatusUnavailable || widget.pendingApprovals > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Card(
              child: ListTile(
                leading: Badge(
                  label: Text(
                    widget.approvalStatusUnavailable
                        ? '!'
                        : '${widget.pendingApprovals}',
                  ),
                  child: Icon(
                    widget.approvalStatusUnavailable
                        ? Icons.warning_amber_rounded
                        : Icons.verified_user_outlined,
                  ),
                ),
                title: Text(
                  widget.approvalStatusUnavailable
                      ? loc.approvalsNeedReview
                      : loc.approvalsWaitingCount(widget.pendingApprovals),
                ),
                subtitle: Text(
                  widget.approvalStatusUnavailable
                      ? widget.approvalsLoaded
                            ? loc.approvalsStaleCount
                            : loc.approvalsStatusUnavailable
                      : loc.approvalsSubtitle,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => widget.onOpenRoute(AppRoute.approvals),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TextField(
            controller: _searchController,
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: loc.searchMenuHint,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: loc.clearSearchTooltip,
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                      icon: const Icon(Icons.close),
                    ),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
            children: [
              for (final section in _sectionOrder)
                if (menuEntries.any((entry) => entry.section == section)) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 6),
                    child: Text(
                      section.toUpperCase(),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: context.simpulMuted,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                  for (final entry in menuEntries.where(
                    (e) => e.section == section,
                  ))
                    ListTile(
                      selected: false,
                      leading: entry.route == AppRoute.approvals
                          ? Badge(
                              isLabelVisible:
                                  widget.approvalStatusUnavailable ||
                                  widget.pendingApprovals > 0,
                              label: Text(
                                widget.approvalStatusUnavailable
                                    ? '!'
                                    : '${widget.pendingApprovals}',
                              ),
                              child: Icon(
                                widget.approvalStatusUnavailable
                                    ? Icons.warning_amber_rounded
                                    : entry.icon,
                              ),
                            )
                          : Icon(entry.icon),
                      title: Text(routeLabel(loc, entry.route)),
                      subtitle: entry.route == AppRoute.approvals
                          ? Text(
                              widget.approvalStatusUnavailable
                                  ? widget.approvalsLoaded
                                        ? loc.cannotRefreshCount
                                        : loc.statusUnavailable
                                  : !widget.approvalsLoaded
                                  ? loc.loadingApprovalStatus
                                  : widget.pendingApprovals == 0
                                  ? loc.noActionsWaiting
                                  : loc.actionsWaitingCount(
                                      widget.pendingApprovals,
                                    ),
                            )
                          : null,
                      onTap: () => widget.onOpenRoute(entry.route),
                    ),
                ],
              if (menuEntries.isEmpty)
                StatusViews.empty(context, message: loc.menuNotFound),
            ],
          ),
        ),
      ],
    );
  }
}
