import 'package:flutter/material.dart';

import '../app/app_routes.dart';
import '../app/route_labels.dart';
import '../data/models.dart';
import '../l10n/generated/app_localizations.dart' show AppLocalizations;
import '../l10n/loc.dart';
import '../ui/theme.dart';
import '../ui/tiko_mark.dart';

/// Wide-layout shell (desktop / wide browser): rel percakapan di kiri —
/// laporan UI/UX (Grok, Des 2026) §1: rel kiri adalah daftar utas, bukan
/// katalog modul. Susunan: percakapan baru + cari + grup Hari ini/Kemarin/
/// Lebih lama, antrian Kerja, Memori, lalu sisa route tetap terjangkau
/// lewat "Sistem" yang dilipat (route tidak dihapus).
class DesktopShell extends StatelessWidget {
  const DesktopShell({
    super.key,
    required this.selected,
    required this.onSelect,
    required this.child,
    this.pendingApprovals = 0,
    this.entries = kAppRoutes,
    this.sessions = const [],
    this.currentSession = '',
    this.onNewChat,
    this.onSelectSession,
  });

  final AppRoute selected;
  final ValueChanged<AppRoute> onSelect;
  final Widget child;

  /// Destinasi aktif - difilter per mode Simple/Advanced (GUI-P2-01).
  final List<AppRouteInfo> entries;

  /// Jumlah approval pending (GUI-P0-06): badge pada destinasi Approvals.
  final int pendingApprovals;

  /// Laporan Grok: daftar sesi untuk rel percakapan. Kosong = rel memakai
  /// susunan lama (shell test / host tanpa data).
  final List<SessionSummary> sessions;

  /// ID sesi aktif untuk penandaan tile percakapan.
  final String currentSession;

  final VoidCallback? onNewChat;
  final ValueChanged<String>? onSelectSession;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 248,
          child: _Sidebar(
            entries: entries,
            selected: selected,
            pendingApprovals: pendingApprovals,
            onSelect: onSelect,
            sessions: sessions,
            currentSession: currentSession,
            onNewChat: onNewChat,
            onSelectSession: onSelectSession,
          ),
        ),
        VerticalDivider(width: 1, color: context.simpulBorder),
        Expanded(child: child),
      ],
    );
  }
}

class _Sidebar extends StatefulWidget {
  const _Sidebar({
    required this.entries,
    required this.selected,
    required this.pendingApprovals,
    required this.onSelect,
    required this.sessions,
    required this.currentSession,
    this.onNewChat,
    this.onSelectSession,
  });

  final List<AppRouteInfo> entries;
  final AppRoute selected;
  final int pendingApprovals;
  final ValueChanged<AppRoute> onSelect;
  final List<SessionSummary> sessions;
  final String currentSession;
  final VoidCallback? onNewChat;
  final ValueChanged<String>? onSelectSession;

  @override
  State<_Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<_Sidebar> {
  bool toolsExpanded = false;
  String _sessionQuery = '';

  /// Laporan Grok: antrian Kerja — izin, tugas, riset, run dalam satu
  /// kelompok; Chat & Workspace tetap di depan.
  static const workRoutes = {
    AppRoute.chat,
    AppRoute.dashboard,
    AppRoute.approvals,
    AppRoute.tasks,
    AppRoute.research,
    AppRoute.runs,
    AppRoute.mission,
  };

  static const memoryRoutes = {AppRoute.memory};

  @override
  void initState() {
    super.initState();
    toolsExpanded = _isSistemRoute(widget.entries, widget.selected);
  }

  @override
  void didUpdateWidget(covariant _Sidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selectedIsSistem = _isSistemRoute(widget.entries, widget.selected);
    final wasSelectedSistem = _isSistemRoute(
      oldWidget.entries,
      oldWidget.selected,
    );
    if (selectedIsSistem &&
        (widget.selected != oldWidget.selected || !wasSelectedSistem)) {
      toolsExpanded = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final work = widget.entries
        .where((entry) => workRoutes.contains(entry.route))
        .toList();
    final memory = widget.entries
        .where((entry) => memoryRoutes.contains(entry.route))
        .toList();
    final hasConversations =
        widget.sessions.isNotEmpty || widget.onNewChat != null;
    return Material(
      color: context.simpulPanel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 14, 10),
            child: Row(
              children: [
                // Laporan Grok §3: aksen dipakai sedikit — logo netral
                // ber-border, aksen hanya untuk kirim/fokus/status hidup.
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: context.simpulSurfaceHover,
                    borderRadius: BorderRadius.circular(
                      SimpulTheme.radiusSmall,
                    ),
                    border: Border.all(color: context.simpulBorder),
                  ),
                  child: const Center(child: TikoMark(size: 20)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tiko Agent',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        loc.appSubtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: context.simpulMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (widget.onNewChat != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
              child: FilledButton.icon(
                key: const Key('btn-rail-new-chat'),
                onPressed: widget.onNewChat,
                icon: const Icon(Icons.add_comment_outlined, size: 18),
                label: Text(loc.railNewChat),
              ),
            ),
          if (hasConversations)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
              child: TextField(
                key: const Key('rail-search'),
                onChanged: (value) => setState(() => _sessionQuery = value),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: loc.railSearchHint,
                  prefixIcon: const Icon(Icons.search, size: 18),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hasConversations)
                    _conversationSection(context, loc),
                  _section(
                    context,
                    loc,
                    'railWork',
                    work,
                    filter: (e) => workRoutes.contains(e.route),
                  ),
                  _section(
                    context,
                    loc,
                    'railMemory',
                    memory,
                    filter: (e) => memoryRoutes.contains(e.route),
                  ),
                  const Divider(height: 24),
                  Semantics(
                    expanded: toolsExpanded,
                    child: ListTile(
                      dense: true,
                      minTileHeight: 44,
                      title: Text(
                        loc.navExplore,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: context.simpulMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      trailing: Icon(
                        toolsExpanded ? Icons.expand_less : Icons.expand_more,
                        color: context.simpulMuted,
                      ),
                      onTap: () =>
                          setState(() => toolsExpanded = !toolsExpanded),
                    ),
                  ),
                  if (toolsExpanded) ...[
                    _section(
                      context,
                      loc,
                      'Workspace',
                      widget.entries,
                      filter: (e) => !workRoutes.contains(e.route),
                    ),
                    _section(
                      context,
                      loc,
                      'Agents',
                      widget.entries,
                      filter: (e) => !workRoutes.contains(e.route),
                    ),
                    _section(
                      context,
                      loc,
                      'Knowledge',
                      widget.entries,
                      filter: (e) => !workRoutes.contains(e.route),
                    ),
                    _section(
                      context,
                      loc,
                      'Connections',
                      widget.entries,
                      filter: (e) => !workRoutes.contains(e.route),
                    ),
                    _section(
                      context,
                      loc,
                      'Control',
                      widget.entries,
                      filter: (e) => !workRoutes.contains(e.route),
                    ),
                    _section(
                      context,
                      loc,
                      'Settings',
                      widget.entries,
                      filter: (e) => !workRoutes.contains(e.route),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Laporan Grok §1: utas dikelompokkan Hari ini / Kemarin / Lebih lama,
  /// terfilter lokal lewat kotak cari di atas.
  Widget _conversationSection(BuildContext context, AppLocalizations loc) {
    final query = _sessionQuery.trim().toLowerCase();
    final visible = widget.sessions
        .where((session) => !session.archived)
        .where(
          (session) =>
              query.isEmpty ||
              session.displayTitle.toLowerCase().contains(query) ||
              session.id.toLowerCase().contains(query),
        )
        .toList()
      ..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        return b.updatedAt.compareTo(a.updatedAt);
      });
    if (visible.isEmpty) return const SizedBox.shrink();
    final now = DateTime.now();
    final today = <SessionSummary>[];
    final yesterday = <SessionSummary>[];
    final older = <SessionSummary>[];
    for (final session in visible) {
      final ts = DateTime.tryParse(session.updatedAt);
      if (ts == null) {
        older.add(session);
      } else if (ts.year == now.year &&
          ts.month == now.month &&
          ts.day == now.day) {
        today.add(session);
      } else if (ts.year == now.year &&
          ts.month == now.month &&
          ts.day == now.day - 1) {
        yesterday.add(session);
      } else {
        older.add(session);
      }
    }
    Widget group(String labelKey, List<SessionSummary> list) {
      if (list.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 2),
            child: Text(
              _railLabel(loc, labelKey),
              style: TextStyle(
                color: context.simpulMuted,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          for (final session in list)
            ListTile(
              dense: true,
              selected: session.id == widget.currentSession,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(
                  SimpulTheme.radiusSmall,
                ),
              ),
              leading: Icon(
                session.pinned
                    ? Icons.push_pin_outlined
                    : Icons.chat_bubble_outline,
                size: 16,
                color: context.simpulMuted,
              ),
              title: Text(
                session.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
              onTap: () => widget.onSelectSession?.call(session.id),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
          child: Semantics(
            header: true,
            child: Text(
              _railLabel(loc, 'railConversations'),
              style: TextStyle(
                color: context.simpulMuted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        group('railToday', today),
        group('railYesterday', yesterday),
        group('railOlder', older),
        const Divider(height: 20),
      ],
    );
  }

  Widget _section(
    BuildContext context,
    AppLocalizations loc,
    String labelKey,
    List<AppRouteInfo> all, {
    required bool Function(AppRouteInfo) filter,
  }) {
    final entries = all.where(filter).toList();
    if (entries.isEmpty) return const SizedBox.shrink();
    final header = labelKey.startsWith('rail')
        ? _railLabel(loc, labelKey)
        : sectionLabel(loc, labelKey).toUpperCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
          child: Semantics(
            header: true,
            child: Text(
              header,
              style: TextStyle(
                color: context.simpulMuted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        for (final entry in entries)
          ListTile(
            dense: true,
            selected: entry.route == widget.selected,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
            ),
            leading: _icon(entry),
            title: Text(routeLabel(loc, entry.route)),
            onTap: () => widget.onSelect(entry.route),
          ),
      ],
    );
  }

  Widget _icon(AppRouteInfo entry) {
    final icon = Icon(entry.icon, size: 19);
    if (entry.route == AppRoute.approvals && widget.pendingApprovals > 0) {
      return Badge(label: Text('${widget.pendingApprovals}'), child: icon);
    }
    return icon;
  }

  bool _isSistemRoute(List<AppRouteInfo> entries, AppRoute route) =>
      entries.any(
        (entry) =>
            entry.route == route &&
            !workRoutes.contains(entry.route) &&
            !memoryRoutes.contains(entry.route),
      );
}

String _railLabel(AppLocalizations loc, String key) => switch (key) {
  'railConversations' => loc.railConversations,
  'railNewChat' => loc.railNewChat,
  'railSearchHint' => loc.railSearchHint,
  'railToday' => loc.railToday,
  'railYesterday' => loc.railYesterday,
  'railOlder' => loc.railOlder,
  'railWork' => loc.railWork,
  'railMemory' => loc.railMemory,
  _ => key,
};
