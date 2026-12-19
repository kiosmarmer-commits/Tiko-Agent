import 'package:flutter/material.dart';
import 'refresh_icon_button.dart';

import '../data/models.dart';
import '../app/app_routes.dart';
import '../app/route_labels.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';
import 'page_header.dart';
import 'result_snack.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// Kolom kanban identik dengan web UI (`KANBAN_STATES` di app.js).
const List<String> kKanbanStates = ['backlog', 'doing', 'done', 'failed'];

/// Task board (GUI-P1-01): sumber data sama dengan web UI (`GET /v1/tasks`).
/// Mutasi opsional memakai endpoint Kanban yang sama dengan tool runtime.
class TaskBoardPage extends StatelessWidget {
  const TaskBoardPage({
    super.key,
    required this.tasks,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.surfaceSection,
    this.onAdd,
    this.onTaskAction,
    this.onDelete,
  });

  final List<TaskItem> tasks;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;

  /// Hermes S8: seksi surface A2UI dinamis yang dirender di atas konten.
  final Widget? surfaceSection;
  final Future<void> Function(String title)? onAdd;
  final Future<void> Function(String id, String action, {String? result})?
      onTaskAction;
  final Future<void> Function(String id)? onDelete;

  List<TaskItem> _ofState(String state) =>
      tasks.where((task) => task.state == state).toList();

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
    String success,
  ) async {
    try {
      await action();
      await onRefresh?.call();
      if (!context.mounted) return;
      showStatusSnack(context, ok: true, message: success);
    } catch (error) {
      if (!context.mounted) return;
      showStatusSnack(context, ok: false, message: '$error');
    }
  }

  Future<void> _openAddDialog(BuildContext context) async {
    final loc = locOf(context);
    final controller = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.taskAddTitle),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: loc.taskTitle,
          ),
          onSubmitted: (value) =>
              Navigator.of(dialogContext).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(locOf(context).cancel),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: Text(locOf(context).addButton),
          ),
        ],
      ),
    );
    controller.dispose();
    final value = title?.trim() ?? '';
    if (value.isEmpty || onAdd == null || !context.mounted) return;
    await _run(
      context,
      () => onAdd!(value),
      loc.taskAdded,
    );
  }

  void _requestAction(BuildContext context, TaskItem task, String action) {
    final loc = locOf(context);
    final callback = onTaskAction;
    if (callback == null) return;
    if (action == 'claim') {
      _run(
        context,
        () => callback(task.id, action),
        loc.taskClaimed,
      );
      return;
    }
    _openResultDialog(context, task, action);
  }

  Future<void> _openResultDialog(
    BuildContext context,
    TaskItem task,
    String action,
  ) async {
    final loc = locOf(context);
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          action == 'complete' ? loc.taskCompleteTitle : loc.taskFailTitle,
        ),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            labelText: loc.taskResultOptional,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(locOf(context).cancel),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text),
            child: Text(
              action == 'complete' ? loc.kanbanDone : loc.kanbanFailed,
            ),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!context.mounted || onTaskAction == null) return;
    await _run(
      context,
      () => onTaskAction!(task.id, action, result: result),
      loc.taskUpdated,
    );
  }

  Future<void> _requestDelete(BuildContext context, TaskItem task) async {
    final loc = locOf(context);
    if (onDelete == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.taskDeleteTitle),
        content: Text(task.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(locOf(context).cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(locOf(context).delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await _run(
      context,
      () => onDelete!(task.id),
      loc.taskDeleted,
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    return Column(
      children: [
        PageHeader(
          title: routeLabel(loc, AppRoute.tasks),
          subtitle: loc.tasksSubtitle(tasks.length),
          online: online,
          trailing: onAdd == null && onRefresh == null
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (onAdd != null)
                      IconButton(
                        tooltip: loc.taskAddTitle,
                        onPressed: () => _openAddDialog(context),
                        icon: const Icon(Icons.add),
                      ),
                    if (onRefresh != null)
                      RefreshIconButton(
                        tooltip: loc.reloadTooltip,
                        onPressed: onRefresh,
                        refreshing: loading,
                      ),
                  ],
                ),
        ),
        if (surfaceSection != null) surfaceSection!,
        if (error != null)
          StatusViews.errorBanner(context, error!, onRetry: onRefresh),
        Expanded(
          child: loading
              ? StatusViews.skeletonList(context, rows: 6, rowHeight: 64)
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final wide =
                        constraints.maxWidth >= TikoTheme.wideGridBreakpoint;
                    return GridView.count(
                      crossAxisCount: wide ? 4 : 2,
                      childAspectRatio: 0.9,
                      padding: const EdgeInsets.all(12),
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      children: [
                        for (final state in kKanbanStates)
                          _KanbanColumn(
                            state: state,
                            tasks: _ofState(state),
                            onAction: onTaskAction == null
                                ? null
                                : _requestAction,
                            onDelete: onDelete == null
                                ? null
                                : _requestDelete,
                          ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _KanbanColumn extends StatelessWidget {
  const _KanbanColumn({
    required this.state,
    required this.tasks,
    this.onAction,
    this.onDelete,
  });

  final String state;
  final List<TaskItem> tasks;
  final void Function(BuildContext context, TaskItem task, String action)?
      onAction;
  final void Function(BuildContext context, TaskItem task)? onDelete;

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    // UI-UX (docs/113): header kolom berlabel terlokalisasi + warna status
    // (identitas kolom, bukan transisi status — warna statis).
    final headerColor = switch (state) {
      'doing' => context.simpulAccent,
      'done' => context.simpulSuccess,
      'failed' => context.simpulDanger,
      _ => context.simpulMuted,
    };
    final headerLabel = switch (state) {
      'backlog' => loc.kanbanBacklog,
      'doing' => loc.kanbanDoing,
      'done' => loc.kanbanDone,
      _ => loc.kanbanFailed,
    };
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: context.simpulSurfaceRaised,
        borderRadius: BorderRadius.circular(SimpulTheme.radius),
        border: Border.all(color: context.simpulBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$headerLabel (${tasks.length})',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
              color: headerColor,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: tasks.isEmpty
                ? Text(
                    loc.kanbanEmpty,
                    style: TextStyle(color: context.simpulMuted, fontSize: 12),
                  )
                : ListView.builder(
                    itemCount: tasks.length,
                    itemBuilder: (context, i) {
                      final task = tasks[i];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: context.simpulPanel,
                          borderRadius: BorderRadius.circular(
                            SimpulTheme.radiusSmall,
                          ),
                          border: Border.all(color: context.simpulBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              task.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              [
                                task.id,
                                if (task.claimedBy.isNotEmpty)
                                  loc.claimedBy(task.claimedBy),
                                if (task.result.isNotEmpty) task.result,
                              ].join(' · '),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: context.simpulMuted,
                                fontSize: 11,
                              ),
                            ),
                            if (onAction != null || onDelete != null)
                              Wrap(
                                spacing: 4,
                                runSpacing: 4,
                                children: [
                                  if (onAction != null &&
                                      task.state == 'backlog')
                                    TextButton(
                                      onPressed: () => onAction!(
                                        context,
                                        task,
                                        'claim',
                                      ),
                                      child: Text(
                                        loc.taskClaim,
                                      ),
                                    ),
                                  if (onAction != null &&
                                      task.state == 'doing') ...[
                                    TextButton(
                                      onPressed: () => onAction!(
                                        context,
                                        task,
                                        'complete',
                                      ),
                                      child: Text(
                                        loc.kanbanDone,
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () => onAction!(
                                        context,
                                        task,
                                        'fail',
                                      ),
                                      child: Text(
                                        loc.kanbanFailed,
                                      ),
                                    ),
                                  ],
                                  if (onDelete != null)
                                    IconButton(
                                      tooltip: loc.taskDeleteTooltip,
                                      onPressed: () =>
                                          onDelete!(context, task),
                                      icon: const Icon(Icons.delete_outline),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
