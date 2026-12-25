import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n/generated/app_localizations.dart';
import 'page_header.dart';
import 'refresh_icon_button.dart';
import 'theme.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// Human-first session history. Technical session IDs stay secondary so a
/// new user can recognize a conversation by title and recency first.
class SessionHistoryView extends StatefulWidget {
  const SessionHistoryView({
    super.key,
    required this.sessions,
    required this.current,
    required this.online,
    required this.loading,
    required this.onRefresh,
    required this.onSelect,
    required this.onRename,
    required this.onDelete,
    this.onTogglePin,
    this.onToggleArchive,
    this.onDuplicate,
    this.onExport,
    this.onCompact,
    this.onBulkDelete,
    this.onNewChat,
    this.error,
    this.embedded = false,
    this.onSearchMessages,
  });

  final List<SessionSummary> sessions;
  final String current;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function() onRefresh;
  final void Function(String id) onSelect;
  final Future<void> Function(String id, String title) onRename;
  final Future<void> Function(String id) onDelete;
  final Future<void> Function(String id, bool pinned)? onTogglePin;
  final Future<void> Function(String id, bool archived)? onToggleArchive;
  final Future<void> Function(String id)? onDuplicate;
  final Future<void> Function(String id, String format)? onExport;

  /// GUI-P4: kompaksi manual sesi (paritas `/compact` TUI). Bila null,
  /// aksi tidak tampil.
  final Future<void> Function(String id)? onCompact;
  final Future<void> Function(List<String> ids)? onBulkDelete;
  final VoidCallback? onNewChat;
  final bool embedded;

  /// Pencarian isi pesan lintas sesi (REST /v1/sessions/search). Bila null,
  /// fitur tidak tampil (host lama / daemon tanpa dukungan).
  final Future<List<Map<String, dynamic>>> Function(
    String query, {
    required int limit,
  })?
  onSearchMessages;

  @override
  State<SessionHistoryView> createState() => _SessionHistoryViewState();
}

class _SessionHistoryViewState extends State<SessionHistoryView> {
  final search = TextEditingController();
  List<Map<String, dynamic>> _messageHits = [];
  bool _searchingMessages = false;
  bool _messageHitsRan = false;
  String? _messageSearchError;
  int _messageSearchGeneration = 0;

  void _onSearchChanged(String _) {
    // Invalidate any in-flight request immediately. Results are only valid for
    // the exact query that started them.
    _messageSearchGeneration++;
    setState(() {
      _messageHits = [];
      _searchingMessages = false;
      _messageHitsRan = false;
      _messageSearchError = null;
    });
  }

  Future<void> _runMessageSearch(String query) async {
    final handler = widget.onSearchMessages;
    final normalizedQuery = query.trim();
    if (handler == null || normalizedQuery.isEmpty) return;
    final generation = ++_messageSearchGeneration;
    setState(() {
      _searchingMessages = true;
      _messageHits = [];
      _messageHitsRan = false;
      _messageSearchError = null;
    });
    try {
      final hits = await handler(normalizedQuery, limit: 20);
      if (!mounted ||
          generation != _messageSearchGeneration ||
          search.text.trim() != normalizedQuery) {
        return;
      }
      setState(() {
        _messageHits = hits;
        _searchingMessages = false;
        _messageHitsRan = true;
      });
    } catch (e) {
      if (!mounted ||
          generation != _messageSearchGeneration ||
          search.text.trim() != normalizedQuery) {
        return;
      }
      setState(() {
        _messageHits = [];
        _searchingMessages = false;
        _messageHitsRan = true;
        _messageSearchError = '$e';
      });
    }
  }
  String viewFilter = 'all';
  String? channelFilter;
  String? metaFilter;
  bool selecting = false;
  final selectedIds = <String>{};

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Iterable<SessionSummary> get _visibleSessions {
    return widget.sessions.where((session) {
      if (viewFilter == 'pinned' && (!session.pinned || session.archived)) {
        return false;
      }
      if (viewFilter == 'archived' && !session.archived) return false;
      if (viewFilter == 'all' && session.archived) return false;
      if (channelFilter != null && session.channel != channelFilter) {
        return false;
      }
      if (metaFilter != null && _metaKey(session) != metaFilter) return false;
      return true;
    });
  }

  List<SessionSummary> get _filtered {
    final query = search.text.trim().toLowerCase();
    final result = _visibleSessions.where((session) {
      if (query.isEmpty) return true;
      return session.displayTitle.toLowerCase().contains(query) ||
          session.channel.toLowerCase().contains(query) ||
          session.id.toLowerCase().contains(query);
    }).toList()..sort(_compareSessions);
    return result;
  }

  List<String> get _channelOptions {
    final seen = <String>{};
    for (final session in widget.sessions) {
      if (session.channel.trim().isNotEmpty) seen.add(session.channel);
    }
    return seen.toList()..sort();
  }

  List<String> get _metaOptions {
    final seen = <String>{};
    for (final session in widget.sessions) {
      final key = _metaKey(session);
      if (key != null) seen.add(key);
    }
    return seen.toList()..sort();
  }

  String? _metaKey(SessionSummary session) {
    final provider = session.provider.trim();
    final model = session.model.trim();
    if (provider.isEmpty && model.isEmpty) return null;
    if (provider.isEmpty) return 'model · $model';
    if (model.isEmpty || model == provider) return provider;
    return '$provider · $model';
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('id'));
    final query = search.text.trim().toLowerCase();
    final filtered = _filtered;
    final grouped = <String, List<SessionSummary>>{};
    for (final session in filtered) {
      grouped
          .putIfAbsent(
            _groupLabelFor(loc, session),
            () => [],
          )
          .add(session);
    }
    final selectingNow = selecting && widget.onBulkDelete != null;
    final content = Column(
      children: [
        if (!widget.embedded)
          PageHeader(
            title: selectingNow
                ? loc.selectedCount(selectedIds.length)
                : loc.historyTitle,
            subtitle: selectingNow
                ? loc.visibleConversations(filtered.length)
                : loc.savedConversations(widget.sessions.length),
            online: widget.online,
            trailing: Wrap(
              spacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (widget.onBulkDelete != null)
                  IconButton(
                    key: const Key('btn-history-select'),
                    tooltip: selectingNow
                        ? loc.deselectTooltip
                        : loc.selectConversationsTooltip,
                    onPressed: () => setState(() {
                      final enteringSelection = !selecting;
                      selecting = enteringSelection;
                      selectedIds.clear();
                      if (enteringSelection) {
                        // Keep bulk-selection scope explicit and consistent
                        // from the very first rendered frame.
                        viewFilter = 'all';
                        channelFilter = null;
                        metaFilter = null;
                      }
                    }),
                    icon: Icon(
                      selectingNow ? Icons.close_outlined : Icons.checklist,
                    ),
                  ),
                if (selectingNow && selectedIds.isNotEmpty)
                  IconButton(
                    key: const Key('btn-history-bulk-delete'),
                    tooltip: loc.deleteSelectedTooltip,
                    onPressed: () => _confirmBulkDelete(context),
                    icon: Icon(
                      Icons.delete_sweep,
                      color: context.simpulDanger,
                    ),
                  ),
                if (widget.onNewChat != null && !selectingNow)
                  FilledButton.icon(
                    key: const Key('btn-history-new-chat'),
                    onPressed: widget.onNewChat,
                    icon: const Icon(Icons.add_outlined, size: 18),
                    label: Text(loc.newChatButton),
                  ),
                RefreshIconButton(
                  tooltip: loc.refreshHistoryTooltip,
                  onPressed: widget.onRefresh,
                  refreshing: widget.loading,
                ),
              ],
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            widget.embedded ? 12 : 20,
            widget.embedded ? 10 : 16,
            widget.embedded ? 12 : 20,
            8,
          ),
          child: TextField(
            controller: search,
            onChanged: _onSearchChanged,
            onSubmitted: (value) => unawaited(_runMessageSearch(value)),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: Icon(Icons.search_outlined),
              hintText: widget.onSearchMessages == null
                  ? loc.searchHistoryHint
                  : loc.searchMessagesHint,
              isDense: true,
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: loc.clearSearchTooltip,
                      onPressed: () {
                        search.clear();
                        _messageSearchGeneration++;
                        setState(() {
                          _messageHits = [];
                          _searchingMessages = false;
                          _messageHitsRan = false;
                          _messageSearchError = null;
                        });
                      },
                      icon: const Icon(Icons.close_outlined),
                    ),
            ),
          ),
        ),
        _FilterBar(
          embedded: widget.embedded,
          viewFilter: viewFilter,
          channelFilter: channelFilter,
          metaFilter: metaFilter,
          channels: _channelOptions,
          metas: _metaOptions,
          enabled: !selectingNow,
          onViewChanged: (value) => setState(() => viewFilter = value),
          onChannelChanged: (value) => setState(() => channelFilter = value),
          onMetaChanged: (value) => setState(() => metaFilter = value),
        ),
        if (query.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
              child: Text(
                loc.searchResults(filtered.length, search.text.trim()),
                style: TextStyle(color: context.simpulMuted, fontSize: 12),
              ),
            ),
          ),
        if (_searchingMessages)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Center(child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )),
          )
        else if (_messageSearchError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              loc.searchMessagesFailed(_messageSearchError!),
              style: TextStyle(color: context.simpulDanger, fontSize: 12),
            ),
          )
        else if (query.isNotEmpty && _messageHits.isNotEmpty)
          _MessageSearchSection(
            hits: _messageHits,
            count: _messageHits.length,
            query: query,
            onSelect: (id) {
              widget.onSelect(id);
            },
          )
        else if (query.isNotEmpty &&
            widget.onSearchMessages != null &&
            _messageHitsRan)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              loc.searchMessagesNone,
              style: TextStyle(color: context.simpulMuted, fontSize: 12),
            ),
          ),
        if (widget.loading) StatusViews.loadingBanner(context),
        if (widget.error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              widget.error!,
              style: TextStyle(color: context.simpulDanger),
            ),
          ),
        Expanded(
          child: filtered.isEmpty
              ? _EmptyHistory(query: query)
              : ListView(
                  padding: EdgeInsets.fromLTRB(
                    widget.embedded ? 8 : 12,
                    4,
                    widget.embedded ? 8 : 12,
                    20,
                  ),
                  children: [
                    for (final entry in grouped.entries)
                      _group(context, loc, entry.key, entry.value),
                  ],
                ),
        ),
      ],
    );
    return content;
  }

  String _groupLabelFor(AppLocalizations loc, SessionSummary session) {
    if (!session.archived && session.pinned && viewFilter == 'all') {
      return loc.pinnedGroup;
    }
    return _sessionGroupLabel(loc, session.updatedAt);
  }

  int _compareSessions(SessionSummary a, SessionSummary b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    final aDate = DateTime.tryParse(a.updatedAt);
    final bDate = DateTime.tryParse(b.updatedAt);
    if (aDate == null && bDate == null) return 0;
    if (aDate == null) return 1;
    if (bDate == null) return -1;
    return bDate.compareTo(aDate);
  }

  Widget _group(
    BuildContext context,
    AppLocalizations loc,
    String label,
    List<SessionSummary> sessions,
  ) {
    if (sessions.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 5),
          child: Text(
            label.toUpperCase(),
            style: TextStyle(
              color: context.simpulMuted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
        ),
        for (final session in sessions)
          _HistoryTile(
            loc: loc,
            session: session,
            selected: !selecting && session.id == widget.current,
            checking: selecting && selectedIds.contains(session.id),
            selectionMode: selecting,
            onTap: () => selecting
                ? _toggleSelect(session.id)
                : widget.onSelect(session.id),
            onRename: () => _rename(context, session),
            onDelete: () => _delete(context, session),
            onTogglePin: widget.onTogglePin == null
                ? null
                : () => widget.onTogglePin!(session.id, !session.pinned),
            onToggleArchive: widget.onToggleArchive == null
                ? null
                : () => widget.onToggleArchive!(session.id, !session.archived),
            onDuplicate: widget.onDuplicate == null
                ? null
                : () => widget.onDuplicate!(session.id),
            onExport: widget.onExport == null
                ? null
                : (format) => widget.onExport!(session.id, format),
            onCompact: widget.onCompact == null
                ? null
                : () => widget.onCompact!(session.id),
            onLongPress: widget.onBulkDelete == null
                ? null
                : () => _toggleSelect(session.id),
          ),
      ],
    );
  }

  void _toggleSelect(String id) {
    setState(() {
      if (!selectedIds.remove(id)) selectedIds.add(id);
    });
  }

  Future<void> _confirmBulkDelete(BuildContext context) async {
    final loc = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('id'));
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.deleteSelectedTitle(selectedIds.length)),
        content: Text(loc.deleteSelectedBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            key: const Key('btn-history-bulk-delete-confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(loc.delete),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.onBulkDelete?.call(selectedIds.toList());
      if (mounted) {
        setState(() {
          selecting = false;
          selectedIds.clear();
        });
      }
    }
  }

  Future<void> _rename(BuildContext context, SessionSummary session) async {
    final loc = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('id'));
    final controller = TextEditingController(text: session.displayTitle);
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.renameConversationTitle),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: loc.renameHint),
          onSubmitted: (value) => Navigator.pop(dialogContext, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text(loc.save),
          ),
        ],
      ),
    );
    final trimmed = title?.trim() ?? '';
    if (trimmed.isNotEmpty && trimmed != session.displayTitle) {
      await widget.onRename(session.id, trimmed);
    }
    controller.dispose();
  }

  Future<void> _delete(BuildContext context, SessionSummary session) async {
    final loc = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('id'));
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.deleteConversationTitle),
        content: Text(loc.deleteConversationBody(session.displayTitle)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(loc.delete),
          ),
        ],
      ),
    );
    if (confirmed == true) await widget.onDelete(session.id);
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.embedded,
    required this.viewFilter,
    required this.channelFilter,
    required this.metaFilter,
    required this.channels,
    required this.metas,
    required this.enabled,
    required this.onViewChanged,
    required this.onChannelChanged,
    required this.onMetaChanged,
  });

  final bool embedded;
  final String viewFilter;
  final String? channelFilter;
  final String? metaFilter;
  final List<String> channels;
  final List<String> metas;
  final bool enabled;
  final void Function(String value) onViewChanged;
  final void Function(String? value) onChannelChanged;
  final void Function(String? value) onMetaChanged;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('id'));
    final hasFilters = channelFilter != null || metaFilter != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(embedded ? 12.0 : 20.0, 0, 12, 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ChoiceChip(
            key: const Key('chip-history-view-all'),
            label: Text(loc.allFilter),
            selected: viewFilter == 'all',
            onSelected: enabled ? (_) => onViewChanged('all') : null,
          ),
          ChoiceChip(
            key: const Key('chip-history-view-pinned'),
            label: Text(loc.pinnedGroup),
            selected: viewFilter == 'pinned',
            onSelected: enabled ? (_) => onViewChanged('pinned') : null,
          ),
          ChoiceChip(
            key: const Key('chip-history-view-archived'),
            label: Text(loc.archivedFilter),
            selected: viewFilter == 'archived',
            onSelected: enabled ? (_) => onViewChanged('archived') : null,
          ),
          if (channels.isNotEmpty)
            _DropdownFilter(
              width: 190,
              filterKey: 'filter-history-channel',
              value: channelFilter,
              allLabel: loc.allChannelsFilter,
              options: [
                for (final channel in channels) (value: channel, label: channel),
              ],
              enabled: enabled,
              onChanged: onChannelChanged,
            ),
          if (metas.isNotEmpty)
            _DropdownFilter(
              width: 210,
              filterKey: 'filter-history-meta',
              value: metaFilter,
              allLabel: loc.allProviderModelFilter,
              options: [for (final meta in metas) (value: meta, label: meta)],
              enabled: enabled,
              onChanged: onMetaChanged,
            ),
          if (hasFilters)
            TextButton.icon(
              onPressed: enabled
                  ? () {
                      onChannelChanged(null);
                      onMetaChanged(null);
                    }
                  : null,
              icon: const Icon(Icons.filter_alt_off, size: 16),
              label: Text(loc.resetFilters),
            ),
        ],
      ),
    );
  }
}

class _DropdownFilter extends StatelessWidget {
  const _DropdownFilter({
    required this.width,
    required this.filterKey,
    required this.value,
    required this.allLabel,
    required this.options,
    required this.enabled,
    required this.onChanged,
  });

  final double width;
  final String filterKey;
  final String? value;
  final String allLabel;
  final List<({String value, String label})> options;
  final bool enabled;
  final void Function(String? value) onChanged;

  String get _label {
    for (final option in options) {
      if (option.value == value) return option.label;
    }
    return allLabel;
  }

  @override
  Widget build(BuildContext context) {
    final label = _label;
    return Container(
      width: width,
      decoration: BoxDecoration(
        border: Border.all(color: context.simpulBorder),
        borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: DropdownButton<String>(
        key: Key(filterKey),
        value: label == allLabel ? null : label,
        isExpanded: true,
        isDense: true,
        underline: const SizedBox.shrink(),
        icon: Icon(Icons.keyboard_arrow_down, size: 18,
            color: context.simpulMuted),
        hint: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: context.simpulMuted, fontSize: 12),
        ),
        items: [
          DropdownMenuItem(value: null, child: Text(allLabel, style: TextStyle(color: context.simpulMuted, fontSize: 12))),
          for (final option in options)
            DropdownMenuItem(value: option.value, child: Text(option.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: enabled ? onChanged : null,
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.loc,
    required this.session,
    required this.selected,
    required this.checking,
    required this.selectionMode,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
    this.onTogglePin,
    this.onToggleArchive,
    this.onDuplicate,
    this.onExport,
    this.onCompact,
    this.onLongPress,
  });

  final AppLocalizations loc;
  final SessionSummary session;
  final bool selected;
  final bool checking;
  final bool selectionMode;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final VoidCallback? onTogglePin;
  final VoidCallback? onToggleArchive;
  final VoidCallback? onDuplicate;
  final void Function(String format)? onExport;
  final VoidCallback? onCompact;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final loc = this.loc;
    final title = session.title.trim().isEmpty || session.title == session.id
        ? loc.untitledConversation
        : session.title.trim();
    final channel = session.channel.trim().isEmpty
        ? loc.localChannel
        : session.channel;
    final statusParts = <String>[];
    if (selected && !selectionMode) statusParts.add(loc.activeStatus);
    if (session.lastFailed) statusParts.add(loc.failedStatus);
    final meta = session.model.trim().isEmpty
        ? session.provider.trim()
        : '${session.provider.trim()} · ${session.model.trim()}';
    final subtitleParts = <String>[
      if (statusParts.isNotEmpty) statusParts.join(' · '),
      sessionAgeLabel(loc, session.updatedAt),
      channel,
      loc.turnCount(session.turns),
      if (meta.isNotEmpty) meta,
    ];
    return Semantics(
      selected: selected || checking,
      button: true,
      label: selected ? loc.activeSessionSemantic(title) : title,
      child: ListTile(
        selected: selected,
        selectedTileColor: context.simpulSurfaceSelected,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SimpulTheme.radiusSmall),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        leading: selectionMode
            ? Checkbox(
                key: Key('history-check-${session.id}'),
                value: checking,
                onChanged: (_) => onTap(),
              )
            : CircleAvatar(
                radius: 17,
                backgroundColor: session.lastFailed
                    ? context.simpulDanger.withValues(alpha: 0.15)
                    : context.simpulSurfaceRaised,
                child: Icon(
                  session.lastFailed
                      ? Icons.error_outline
                      : Icons.chat_bubble_outline,
                  size: 17,
                  color: session.lastFailed
                      ? context.simpulDanger
                      : context.simpulMuted,
                ),
              ),
        title: Row(
          children: [
            Expanded(
              child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if (session.pinned && !selectionMode)
              Icon(
                Icons.push_pin,
                size: 14,
                color: context.simpulWarn,
              ),
          ],
        ),
        subtitle: Text(
          subtitleParts.join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: session.lastFailed
                ? context.simpulDanger
                : context.simpulMuted,
            fontSize: 11,
          ),
        ),
        trailing: selectionMode
            ? null
            : PopupMenuButton<String>(
                tooltip: loc.conversationOptions,
                onSelected: (action) {
                  switch (action) {
                    case 'rename':
                      onRename();
                    case 'delete':
                      onDelete();
                    case 'toggle_pin':
                      onTogglePin?.call();
                    case 'toggle_archive':
                      onToggleArchive?.call();
                    case 'duplicate':
                      onDuplicate?.call();
                    case 'export_md':
                      onExport?.call('md');
                    case 'export_json':
                      onExport?.call('json');
                    case 'export_txt':
                      onExport?.call('txt');
                    case 'compact':
                      onCompact?.call();
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(value: 'rename', child: Text(loc.renameAction)),
                  if (onTogglePin != null)
                    PopupMenuItem(
                      value: 'toggle_pin',
                      child: Text(session.pinned
                          ? loc.unpinAction
                          : loc.pinAction),
                    ),
                  if (onToggleArchive != null)
                    PopupMenuItem(
                      value: 'toggle_archive',
                      child: Text(session.archived
                          ? loc.unarchiveAction
                          : loc.archiveAction),
                    ),
                  if (onDuplicate != null)
                    PopupMenuItem(
                      value: 'duplicate',
                      child: Text(loc.duplicateForkAction),
                    ),
                  if (onExport != null) ...[
                    PopupMenuItem(
                      value: 'export_md',
                      child: Text(loc.exportMdAction),
                    ),
                    PopupMenuItem(
                      value: 'export_json',
                      child: Text(loc.exportJsonAction),
                    ),
                    PopupMenuItem(
                      value: 'export_txt',
                      child: Text(loc.exportTxtAction),
                    ),
                  ],
                  if (onCompact != null)
                    PopupMenuItem(
                      value: 'compact',
                      child: Text(loc.compactSessionAction),
                    ),
                  const PopupMenuDivider(),
                  PopupMenuItem(value: 'delete', child: Text(loc.delete)),
                ],
              ),
        onTap: onTap,
        onLongPress: onLongPress,
      ),
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('id'));
    return StatusViews.empty(
      context,
      message: query.isEmpty ? loc.emptyHistory : loc.noResults,
      detail: query.isEmpty ? loc.emptyHistoryDetail : loc.noResultsDetail,
      icon: Icons.forum_outlined,
    );
  }
}

String sessionAgeLabel(AppLocalizations loc, String raw) {
  final parsed = DateTime.tryParse(raw)?.toLocal();
  if (parsed == null) return loc.unknownTime;
  final delta = DateTime.now().difference(parsed);
  if (delta.isNegative || delta.inMinutes < 1) return loc.justNow;
  if (delta.inHours < 1) return loc.minutesAgo(delta.inMinutes);
  if (delta.inDays < 1) return loc.hoursAgo(delta.inHours);
  if (delta.inDays < 7) return loc.daysAgo(delta.inDays);
  return '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
}

String _sessionGroupLabel(AppLocalizations loc, String raw) {
  final parsed = DateTime.tryParse(raw)?.toLocal();
  if (parsed == null) return loc.noDateGroup;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final date = DateTime(parsed.year, parsed.month, parsed.day);
  final days = today.difference(date).inDays;
  if (days <= 0) return loc.todayGroup;
  if (days == 1) return loc.yesterdayGroup;
  if (days < 7) return loc.thisWeekGroup;
  return loc.olderGroup;
}

/// Hasil pencarian isi pesan lintas sesi: tile ringkas per hit — judul sesi
/// (fallback id), chip role, snippet — tap membuka sesi asal.
class _MessageSearchSection extends StatelessWidget {
  const _MessageSearchSection({
    required this.hits,
    required this.count,
    required this.query,
    required this.onSelect,
  });

  final List<Map<String, dynamic>> hits;
  final int count;

  /// Query pencarian aktif — setiap term di-highlight di judul dan snippet
  /// (case-insensitive), konsisten dengan pencarian dalam sesi chat.
  final String query;
  final void Function(String sessionId) onSelect;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('id'));
    final theme = Theme.of(context);
    return Padding(
      key: const Key('history-message-results'),
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 4),
            child: Text(
              loc.searchMessagesSection(count),
              style: TextStyle(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: hits.length,
              itemBuilder: (context, i) {
                final hit = hits[i];
                final title =
                    (hit['title'] as String?)?.trim().isNotEmpty == true
                        ? hit['title'] as String
                        : (hit['session_id'] as String? ?? '-');
                final snippet = (hit['snippet'] as String? ?? '')
                    .replaceAll('\n', ' ')
                    .trim();
                final highlightStyle = (theme.textTheme.bodySmall ??
                        const TextStyle(fontSize: 12))
                    .copyWith(
                  backgroundColor: theme.colorScheme.primaryContainer,
                  color: theme.colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                );
                TextSpan mark(String text, TextStyle base) {
                  var span = TextSpan(text: text, style: base);
                  for (final term in query.trim().split(RegExp(r'\s+'))) {
                    if (term.isEmpty) continue;
                    span = applyQueryHighlight(span, term, highlightStyle);
                  }
                  return span;
                }

                return ListTile(
                  key: Key('msg-hit-$i'),
                  dense: true,
                  leading: Icon(
                    (hit['role'] as String? ?? 'user') == 'assistant'
                        ? Icons.smart_toy_outlined
                        : Icons.person_outline,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  title: Text.rich(
                    mark(title, theme.textTheme.bodyMedium ??
                        const TextStyle(fontSize: 14)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text.rich(
                    mark(snippet, theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ) ??
                        const TextStyle(fontSize: 12)),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () =>
                      onSelect(hit['session_id'] as String? ?? ''),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
