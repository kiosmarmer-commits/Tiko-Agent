import 'package:flutter/material.dart';
import 'refresh_icon_button.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import 'page_header.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

final RegExp _teamIdPattern = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');

/// Halaman Tim Bot (GUI-P4, paritas `bot team` TUI): CRUD tim
/// (`/v1/teams*`) + dialog eksekusi tim (`POST /v1/teams/run`).
class TeamsPage extends StatefulWidget {
  const TeamsPage({
    super.key,
    required this.teams,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.onCreate,
    this.onUpdate,
    this.onDelete,
    this.onRun,
    this.surfaceSection,
  });

  final List<TeamDoc>? teams;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;
  final Future<void> Function(Map<String, dynamic> body)? onCreate;
  final Future<void> Function(String id, Map<String, dynamic> body)? onUpdate;
  final Future<bool> Function(String id)? onDelete;
  final Future<void> Function(Map<String, dynamic> body)? onRun;
  final Widget? surfaceSection;

  @override
  State<TeamsPage> createState() => _TeamsPageState();
}

class _TeamsPageState extends State<TeamsPage> {
  Future<void> _openEditor({TeamDoc? existing}) async {
    final loc = locOf(context);
    final id = TextEditingController(text: existing?.id ?? '');
    final name = TextEditingController(text: existing?.name ?? '');
    final description =
        TextEditingController(text: existing?.description ?? '');
    final members = TextEditingController(
      text: [
        for (final m in existing?.members ?? const <TeamMemberInfo>[])
          '${m.id}: ${m.prompt}',
      ].join('\n'),
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(existing == null
            ? loc.teamsCreateTitle
            : loc.teamsEditTitle(existing.id)),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const Key('team-id-field'),
                  controller: id,
                  enabled: existing == null,
                  decoration: InputDecoration(
                    labelText: loc.teamsIdLabel,
                    hintText: 'marketing-team',
                  ),
                ),
                TextField(
                  key: const Key('team-name-field'),
                  controller: name,
                  decoration: InputDecoration(
                    labelText: loc.teamsNameLabel,
                  ),
                ),
                TextField(
                  controller: description,
                  decoration: InputDecoration(
                    labelText: loc.teamsDescriptionLabel,
                  ),
                ),
                TextField(
                  key: const Key('team-members-field'),
                  controller: members,
                  maxLines: 5,
                  minLines: 3,
                  decoration: InputDecoration(
                    labelText: loc.teamsMembersLabel,
                    hintText: 'planner: buat rencana...\ncoder: tulis kode...',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            key: const Key('team-save-btn'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(loc.saveButton),
          ),
        ],
      ),
    );
    if (saved != true) return;

    final parsedMembers = <TeamMemberInfo>[];
    for (final line in members.text.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final sep = trimmed.indexOf(':');
      if (sep <= 0) continue;
      final memberId = trimmed.substring(0, sep).trim();
      final prompt = trimmed.substring(sep + 1).trim();
      if (memberId.isEmpty || prompt.isEmpty) continue;
      parsedMembers.add(TeamMemberInfo(id: memberId, prompt: prompt));
    }
    if (parsedMembers.isEmpty || name.text.trim().isEmpty) return;

    final body = {
      'name': name.text.trim(),
      'description': description.text.trim(),
      'members': [
        for (final m in parsedMembers) m.toMap(),
      ],
    };
    if (existing == null) {
      final teamId = id.text.trim();
      if (!_teamIdPattern.hasMatch(teamId)) return;
      await widget.onCreate?.call({'id': teamId, ...body});
    } else {
      await widget.onUpdate?.call(existing.id, body);
    }
  }

  Future<void> _openRunDialog(TeamDoc team) async {
    final loc = locOf(context);
    final goal = TextEditingController();
    final verify = TextEditingController();
    var concurrency = 2;
    final started = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(loc.teamsRunTitle(team.name)),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const Key('team-goal-field'),
                  controller: goal,
                  autofocus: true,
                  maxLines: 3,
                  minLines: 2,
                  decoration: InputDecoration(
                    labelText: loc.teamsGoalLabel,
                  ),
                ),
                TextField(
                  controller: verify,
                  decoration: InputDecoration(
                    labelText: loc.teamsVerifyLabel,
                    hintText: 'tests: npm test',
                  ),
                ),
                const SizedBox(height: 12),
                Text(loc.teamsConcurrencyLabel),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final c in const [1, 2, 4, 8])
                      ChoiceChip(
                        label: Text('$c'),
                        selected: c == concurrency,
                        onSelected: (_) =>
                            setDialogState(() => concurrency = c),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(loc.cancel),
            ),
            FilledButton(
              key: const Key('team-run-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(loc.teamsRunButton),
            ),
          ],
        ),
      ),
    );
    if (started != true) return;
    final g = goal.text.trim();
    if (g.isEmpty) return;
    await widget.onRun?.call({
      'goal': g,
      'team_id': team.id,
      'max_concurrency': concurrency,
      if (verify.text.trim().isNotEmpty)
        'verify_command': verify.text.trim(),
    });
  }

  Future<void> _confirmDelete(TeamDoc team) async {
    final loc = locOf(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.teamsDeleteTitle(team.id)),
        content: Text(loc.teamsDeleteConfirm(team.name)),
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
    if (ok != true) return;
    final deleted = await widget.onDelete?.call(team.id) ?? false;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(deleted
            ? loc.teamsDeleted(team.id)
            : loc.teamsDeleteFailed(team.id)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final teams = widget.teams;
    return Column(
      children: [
        PageHeader(
          title: loc.teamsTitle,
          subtitle: loc.teamsSubtitle(teams?.length ?? 0),
          online: widget.online,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.onRefresh != null)
                RefreshIconButton(
                  tooltip: loc.reloadTooltip,
                  onPressed: widget.onRefresh,
                  refreshing: widget.loading,
                ),
              if (widget.onCreate != null)
                FilledButton.icon(
                  key: const Key('team-create-btn'),
                  onPressed: () => _openEditor(),
                  icon: const Icon(Icons.add_outlined),
                  label: Text(loc.teamsCreateButton),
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
          child: teams == null
              ? StatusViews.empty(context, message: loc.teamsEmptyLoading)
              : teams.isEmpty
                  ? StatusViews.empty(context, message: loc.teamsEmpty)
                  : RefreshIndicator(
                      onRefresh: () async => await widget.onRefresh?.call(),
                      child: ListView(
                        padding: const EdgeInsets.only(bottom: 16),
                        children: [
                          for (final team in teams)
                            _TeamCard(
                              team: team,
                              onEdit: () => _openEditor(existing: team),
                              onDelete: () => _confirmDelete(team),
                              onRun: () => _openRunDialog(team),
                            ),
                        ],
                      ),
                    ),
        ),
      ],
    );
  }
}

class _TeamCard extends StatelessWidget {
  const _TeamCard({
    required this.team,
    required this.onEdit,
    required this.onDelete,
    required this.onRun,
  });

  final TeamDoc team;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onRun;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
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
                          team.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'id ${team.id} · '
                        '${loc.teamsMemberCount(team.members.length)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<String>(
                  key: Key('team-menu-${team.id}'),
                  onSelected: (value) {
                    switch (value) {
                      case 'edit':
                        onEdit();
                      case 'run':
                        onRun();
                      case 'delete':
                        onDelete();
                    }
                  },
                  itemBuilder: (menuContext) => [
                    PopupMenuItem(
                      value: 'edit',
                      child: Text(loc.editAction),
                    ),
                    PopupMenuItem(
                      value: 'run',
                      child: Text(loc.teamsRunButton),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(loc.delete),
                    ),
                  ],
                ),
              ],
            ),
            if (team.description.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                team.description,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 8),
            for (final m in team.members)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '· ${m.id} (${m.role}) · ${m.tier}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
