import 'package:flutter/material.dart';

import '../app/app_routes.dart';
import '../app/route_labels.dart';
import '../data/models.dart';
import '../l10n/generated/app_localizations.dart' show AppLocalizations;
import '../l10n/loc.dart';
import '../ui/icons/tiko_icon.dart';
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
    this.collapsed = false,
    this.onToggleRail,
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

  /// UI-UX (docs/114): rail diciutkan (72 px, ikon saja) — memberi ruang
  /// konten lebih besar di layar sempit. State disimpan di settings.
  final bool collapsed;

  /// Null = tombol ciutkan/bentangkan disembunyikan.
  final VoidCallback? onToggleRail;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: collapsed ? 72 : 248,
          child: _Sidebar(
            entries: entries,
            selected: selected,
            pendingApprovals: pendingApprovals,
            onSelect: onSelect,
            sessions: sessions,
            currentSession: currentSession,
            onNewChat: onNewChat,
            onSelectSession: onSelectSession,
            collapsed: collapsed,
            onToggleRail: onToggleRail,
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
    this.collapsed = false,
    this.onToggleRail,
  });

  final List<AppRouteInfo> entries;
  final AppRoute selected;
  final int pendingApprovals;
  final ValueChanged<AppRoute> onSelect;
  final List<SessionSummary> sessions;
  final String currentSession;
  final VoidCallback? onNewChat;
  final ValueChanged<String>? onSelectSession;
  final bool collapsed;
  final VoidCallback? onToggleRail;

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
    if (widget.collapsed) return _buildIconRail(context, loc);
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
                if (widget.onToggleRail != null)
                  IconButton(
                    key: const Key('btn-rail-collapse'),
                    tooltip: loc.railCollapseTooltip,
                    onPressed: widget.onToggleRail,
                    icon: const Icon(Icons.chevron_left, size: 18),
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
                  prefixIcon: const Icon(Icons.search_outlined, size: 18),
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
                  // Sistem dilipat: setiap section hanya memuat route dengan
                  // AppRouteInfo.section yang cocok (GUI-P2-01) — sebelumnya
                  // semua section memakai filter yang sama sehingga setiap
                  // route sistem dirender enam kali (widget duplikat).
                  // UI-UX (docs/107): lipatan "Sistem" membuka dengan
                  // animasi ukuran (AnimatedSize) alih-alih muncul
                  // seketika. Child aktif dibangun kondisional — bukan
                  // AnimatedCrossFade, karena itu tetap membangun kedua
                  // anak (konten terlipat tetap ada di tree). Reduce
                  // motion → durasi nol, konten langsung tampil.
                  AnimatedSize(
                    duration: prefersReducedMotion(context)
                        ? Duration.zero
                        : TikoMotion.durationSm,
                    curve: TikoMotion.easeOut,
                    alignment: Alignment.topCenter,
                    child: !toolsExpanded
                        ? const SizedBox(width: double.infinity)
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final section in const [
                                'Workspace',
                                'Agents',
                                'Knowledge',
                                'Connections',
                                'Control',
                                'Settings',
                              ])
                                _section(
                                  context,
                                  loc,
                                  section,
                                  widget.entries,
                                  filter: (e) =>
                                      e.section == section &&
                                      !workRoutes.contains(e.route) &&
                                      !memoryRoutes.contains(e.route),
                                ),
                            ],
                          ),
                  ),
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
    if (visible.isEmpty) {
      // Celah UX: pencarian tanpa hasil kini memberi umpan balik, bukan
      // menghilang diam-diam. Tanpa query, section tetap sembunyi (belum
      // ada utas sama sekali — kondisi awal yang wajar).
      if (query.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Text(
          loc.railNoResults,
          style: TextStyle(color: context.simpulMuted, fontSize: 12),
        ),
      );
    }
    // Bugfix: pembanding field (day - 1) meleset di tanggal 1 tiap bulan
    // dan mencampur field kalender UTC dengan lokal — pakai batas tengah
    // malam lokal (isBefore membandingkan instan, jadi aman lintas zona).
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final yesterdayStart = todayStart.subtract(const Duration(days: 1));
    final today = <SessionSummary>[];
    final yesterday = <SessionSummary>[];
    final older = <SessionSummary>[];
    for (final session in visible) {
      final ts = _parseTimestamp(session.updatedAt);
      if (ts == null) {
        older.add(session);
      } else if (!ts.isBefore(todayStart)) {
        today.add(session);
      } else if (!ts.isBefore(yesterdayStart)) {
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

  /// UI-UX (docs/114): mode ciutkan — ikon saja (72 px), tooltip + Semantics
  /// tetap lengkap. Daftar percakapan & pencarian sengaja disembunyikan
  /// (butuh lebar); bentangkan untuk mengaksesnya.
  Widget _buildIconRail(BuildContext context, AppLocalizations loc) {
    return Material(
      color: context.simpulPanel,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: context.simpulSurfaceHover,
                borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
                border: Border.all(color: context.simpulBorder),
              ),
              child: const Center(child: TikoMark(size: 20)),
            ),
          ),
          if (widget.onNewChat != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: IconButton(
                key: const Key('btn-rail-new-chat-collapsed'),
                tooltip: loc.railNewChat,
                onPressed: widget.onNewChat,
                icon: const Icon(Icons.add_comment_outlined, size: 18),
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (final entry in widget.entries)
                    Tooltip(
                      message: entry.navigationLabel,
                      child: ListTile(
                        dense: true,
                        selected: entry.route == widget.selected,
                        title: _icon(entry),
                        onTap: () => widget.onSelect(entry.route),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (widget.onToggleRail != null)
            IconButton(
              key: const Key('btn-rail-expand'),
              tooltip: loc.railExpandTooltip,
              onPressed: widget.onToggleRail,
              icon: const Icon(Icons.chevron_right, size: 18),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _icon(AppRouteInfo entry) {
    final icon = TikoIcon(entry.icon, size: 19);
    if (entry.route == AppRoute.approvals && widget.pendingApprovals > 0) {
      // UI-UX (docs/111): angka badge crossfade saat berubah (muncul/hilang
      // tetap seketika — kehadiran badge adalah sinyal, bukan dekorasi).
      return Badge(
        label: AnimatedSwitcher(
          duration: prefersReducedMotion(context)
              ? Duration.zero
              : TikoMotion.durationSm,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(scale: animation, child: child),
          ),
          child: Text('${widget.pendingApprovals}',
              key: ValueKey(widget.pendingApprovals)),
        ),
        child: icon,
      );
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

/// Fail-open parser timestamp sesi: ISO dulu; kalau bukan ISO, angka
/// murni dianggap epoch (>=12 digit = milidetik, selain itu detik). tanpa
/// ini, format alternatif dari daemon membuat semua utas jatuh ke
/// "Lebih lama" karena [DateTime.tryParse] mengembalikan null.
DateTime? _parseTimestamp(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return null;
  final iso = DateTime.tryParse(value);
  if (iso != null) return iso.toLocal();
  final n = int.tryParse(value);
  if (n == null) return null;
  if (value.length >= 12) return DateTime.fromMillisecondsSinceEpoch(n);
  return DateTime.fromMillisecondsSinceEpoch(n * 1000);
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
