import 'package:flutter/material.dart';
import 'refresh_icon_button.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';
import 'page_header.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

final RegExp _botIdPattern = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');

/// Bot/Agent Manager (GUI-P1-04): CRUD profil bot persisten + binding sesi
/// di atas `GET/POST/PATCH/DELETE /v1/bots*`. Satu sumber data dengan web UI
/// (BotStore di tiko_runtime). Sesu yang bisa di-bind diambil dari daftar
/// sesi via [availableSessions].
class BotsPage extends StatefulWidget {
  const BotsPage({
    super.key,
    required this.bots,
    required this.bindings,
    required this.availableSessions,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.surfaceSection,
    this.onCreate,
    this.onUpdate,
    this.onDelete,
    this.onBind,
    this.onUnbind,
  });

  final List<BotProfileItem> bots;
  final Map<String, String> bindings;
  final List<String> availableSessions;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;

  /// Hermes S8: seksi surface A2UI dinamis yang dirender di atas konten.
  final Widget? surfaceSection;
  final Future<void> Function(Map<String, dynamic> body)? onCreate;
  final Future<void> Function(String id, Map<String, dynamic> body)? onUpdate;
  final Future<bool> Function(String id)? onDelete;
  final Future<bool> Function(String botId, String sessionId)? onBind;
  final Future<bool> Function(String botId, String sessionId)? onUnbind;

  @override
  State<BotsPage> createState() => _BotsPageState();
}

class _BotsPageState extends State<BotsPage> {
  String _query = '';

  List<BotProfileItem> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.bots;
    return widget.bots
        .where(
          (b) =>
              b.id.toLowerCase().contains(q) ||
              b.name.toLowerCase().contains(q) ||
              (b.model ?? '').toLowerCase().contains(q),
        )
        .toList();
  }

  int _boundCount(String botId) =>
      widget.bindings.values.where((bot) => bot == botId).length;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final bots = _filtered;
    return Column(
      children: [
        PageHeader(
          title: loc.botsTitle,
          subtitle: loc.botsSubtitle(widget.bots.length),
          online: widget.online,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.onCreate != null)
                IconButton(
                  tooltip: loc.createBotTooltip,
                  onPressed: () => _openCreateDialog(context),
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
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search_outlined),
              hintText: loc.filterBotsHint,
              border: const OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Expanded(
          child: bots.isEmpty
              ? StatusViews.empty(
                  context,
                  message: _query.isEmpty ? loc.noBotsYet : loc.noBotsMatch,
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 16),
                  itemCount: bots.length,
                  itemBuilder: (context, i) {
                    final bot = bots[i];
                    return _BotCard(
                      bot: bot,
                      boundCount: _boundCount(bot.id),
                      onEdit: widget.onUpdate == null
                          ? null
                          : () => _openEditDialog(context, bot),
                      onDelete: widget.onDelete == null
                          ? null
                          : () => _confirmDelete(context, bot),
                      onBindings:
                          widget.onBind == null || widget.onUnbind == null
                          ? null
                          : () => _openBindingsSheet(context, bot),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _openCreateDialog(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final okColor = context.simpulSuccess;
    final failColor = context.simpulDanger;
    final loc = locOf(context);
    final created = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _BotDialog(),
    );
    if (created == null || widget.onCreate == null) return;
    try {
      await widget.onCreate!(created);
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: okColor,
          content: Text(loc.botCreated(created['id'] as String)),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: failColor,
          content: Text(loc.botCreateFailed('$e')),
        ),
      );
    }
  }

  Future<void> _openEditDialog(BuildContext context, BotProfileItem bot) async {
    final messenger = ScaffoldMessenger.of(context);
    final okColor = context.simpulSuccess;
    final failColor = context.simpulDanger;
    final loc = locOf(context);
    final updated = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _BotDialog(existing: bot),
    );
    if (updated == null || widget.onUpdate == null) return;
    try {
      await widget.onUpdate!(bot.id, updated);
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: okColor,
          content: Text(loc.botUpdated(bot.id)),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: failColor,
          content: Text(loc.botUpdateFailed(bot.id, '$e')),
        ),
      );
    }
  }

  Future<void> _confirmDelete(BuildContext context, BotProfileItem bot) async {
    final messenger = ScaffoldMessenger.of(context);
    final okColor = context.simpulSuccess;
    final failColor = context.simpulDanger;
    final loc = locOf(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.deleteBotTitle(bot.id)),
        content: Text(loc.deleteBotBody(bot.id)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(loc.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || widget.onDelete == null) return;
    try {
      final ok = await widget.onDelete!(bot.id);
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: ok ? okColor : failColor,
          content: Text(ok ? loc.botDeleted(bot.id) : loc.botNotFound(bot.id)),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: failColor,
          content: Text(loc.botDeleteFailed(bot.id, '$e')),
        ),
      );
    }
  }

  Future<void> _openBindingsSheet(
    BuildContext context,
    BotProfileItem bot,
  ) async {
    final loc = locOf(context);
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          shrinkWrap: true,
          children: [
            Text(
              loc.bindingsSheetTitle(bot.name.isEmpty ? bot.id : bot.name),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            ...widget.availableSessions.map((session) {
              final boundBot = widget.bindings[session];
              final boundToThis = boundBot == bot.id;
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  boundToThis
                      ? Icons.link_outlined
                      : boundBot != null
                      ? Icons.link_off
                      : Icons.circle_outlined,
                  color: boundToThis
                      ? context.simpulSuccess
                      : boundBot != null
                      ? context.simpulMuted
                      : context.simpulAccent,
                ),
                title: Text(session),
                subtitle: Text(
                  boundToThis
                      ? loc.boundToThis
                      : boundBot != null
                      ? loc.boundToBot(boundBot)
                      : loc.notBound,
                ),
                trailing: boundToThis
                    ? TextButton(
                        onPressed: () async {
                          final ok = await widget.onUnbind!(bot.id, session);
                          if (sheetContext.mounted) {
                            Navigator.of(sheetContext).pop();
                          }
                          _reportBinding(bot.id, session, bind: false, ok: ok);
                        },
                        child: Text(loc.unbindButton),
                      )
                    : (boundBot == null
                          ? TextButton(
                              onPressed: () async {
                                final ok = await widget.onBind!(
                                  bot.id,
                                  session,
                                );
                                if (sheetContext.mounted) {
                                  Navigator.of(sheetContext).pop();
                                }
                                _reportBinding(
                                  bot.id,
                                  session,
                                  bind: true,
                                  ok: ok,
                                );
                              },
                              child: Text(loc.bindButton),
                            )
                          : null),
              );
            }),
            if (widget.availableSessions.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  loc.noBindableSessions,
                  style: TextStyle(color: context.simpulMuted, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _reportBinding(
    String botId,
    String session, {
    required bool bind,
    required bool ok,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    final okColor = context.simpulSuccess;
    final failColor = context.simpulDanger;
    final loc = locOf(context);
    messenger.showSnackBar(
      SnackBar(
        backgroundColor: ok ? okColor : failColor,
        content: Text(
          ok
              ? (bind
                    ? loc.boundReport(session, botId)
                    : loc.unboundReport(session, botId))
              : (bind
                    ? loc.bindFailed(session, botId)
                    : loc.unbindFailed(session, botId)),
        ),
      ),
    );
  }
}

class _BotCard extends StatelessWidget {
  const _BotCard({
    required this.bot,
    required this.boundCount,
    this.onEdit,
    this.onDelete,
    this.onBindings,
  });

  final BotProfileItem bot;
  final int boundCount;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onBindings;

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
          Row(
            children: [
              const Icon(Icons.smart_toy_outlined, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    bot.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
              Text(
                bot.id,
                style: TextStyle(color: context.simpulMuted, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              if (bot.model != null && bot.model!.isNotEmpty) bot.model!,
              loc.allowlistToolCount(bot.toolAllowlist.length),
              loc.boundSessionCount(boundCount),
              if (bot.greeting.isNotEmpty) loc.greetingPresent,
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: context.simpulMuted, fontSize: 12),
          ),
          if (bot.persona.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                bot.persona,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.simpulMuted, fontSize: 12),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(
                tooltip: loc.bindingsTooltip,
                onPressed: onBindings,
                icon: const Icon(Icons.link_outlined, size: 18),
              ),
              IconButton(
                tooltip: loc.editProfileTooltip,
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 18),
              ),
              const Spacer(),
              IconButton(
                tooltip: loc.deleteBotTooltip,
                onPressed: onDelete,
                icon: Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: context.simpulDanger,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Dialog Create/Edit bot: id (create only, divalidasi regex sama dengan
/// BotProfile.isValidId), name, model, greeting, persona multiline, dan
/// tool_allowlist comma-separated.
class _BotDialog extends StatefulWidget {
  const _BotDialog({this.existing});

  final BotProfileItem? existing;

  @override
  State<_BotDialog> createState() => _BotDialogState();
}

class _BotDialogState extends State<_BotDialog> {
  late final TextEditingController _id = TextEditingController(
    text: widget.existing?.id ?? '',
  );
  late final TextEditingController _name = TextEditingController(
    text: widget.existing?.name ?? '',
  );
  late final TextEditingController _model = TextEditingController(
    text: widget.existing?.model ?? '',
  );
  late final TextEditingController _greeting = TextEditingController(
    text: widget.existing?.greeting ?? '',
  );
  late final TextEditingController _persona = TextEditingController(
    text: widget.existing?.persona ?? '',
  );
  late final TextEditingController _allowlist = TextEditingController(
    text: widget.existing?.toolAllowlist.join(', ') ?? '',
  );

  String? _idError;

  @override
  void dispose() {
    _id.dispose();
    _name.dispose();
    _model.dispose();
    _greeting.dispose();
    _persona.dispose();
    _allowlist.dispose();
    super.dispose();
  }

  Map<String, dynamic>? _submit() {
    final id = _id.text.trim();
    final name = _name.text.trim();
    var valid = true;
    if (widget.existing == null && !_botIdPattern.hasMatch(id)) {
      setState(() => _idError = locOf(context).botIdInvalid);
      valid = false;
    }
    if (name.isEmpty) valid = false;
    if (!valid) return null;
    final body = <String, dynamic>{
      'name': name,
      'persona': _persona.text.trim(),
      'greeting': _greeting.text.trim(),
    };
    final model = _model.text.trim();
    body['model'] = model.isEmpty ? null : model;
    if (widget.existing == null) body['id'] = id;
    final tools = _allowlist.text
        .split(',')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    body['tool_allowlist'] = tools;
    return body;
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final isCreate = widget.existing == null;
    return AlertDialog(
      title: Text(
        isCreate ? loc.createBotTitle : loc.editBotTitle(widget.existing!.id),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isCreate)
              TextField(
                controller: _id,
                decoration: InputDecoration(
                  labelText: 'id',
                  hintText: loc.botIdHint,
                  errorText: _idError,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) {
                  if (_idError != null) setState(() => _idError = null);
                },
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'id: ${widget.existing!.id}',
                  style: TextStyle(color: context.simpulMuted, fontSize: 12),
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              decoration: InputDecoration(
                labelText: loc.botNameLabel,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _model,
              decoration: InputDecoration(
                labelText: loc.botModelLabel,
                hintText: loc.botModelHint,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _greeting,
              decoration: InputDecoration(
                labelText: loc.botGreetingLabel,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _persona,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: loc.botPersonaLabel,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _allowlist,
              decoration: InputDecoration(
                labelText: loc.botAllowlistLabel,
                hintText: 'read_file, shell',
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(loc.cancel),
        ),
        FilledButton(
          onPressed: () {
            final body = _submit();
            if (body != null) Navigator.of(context).pop(body);
          },
          child: Text(isCreate ? loc.createButton : loc.save),
        ),
      ],
    );
  }
}
