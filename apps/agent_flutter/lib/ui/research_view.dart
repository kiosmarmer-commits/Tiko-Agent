import 'package:flutter/material.dart';
import 'refresh_icon_button.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import '../ui/theme.dart';
import 'page_header.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

/// Halaman Riset (GUI-P4, paritas `/research` TUI): daftar run riset
/// otomatis (Fase D) + dialog mulai riset baru + detail laporan per run.
class ResearchPage extends StatefulWidget {
  const ResearchPage({
    super.key,
    required this.runs,
    required this.online,
    required this.loading,
    this.error,
    this.onRefresh,
    this.onStart,
    this.onShowDetail,
    this.surfaceSection,
  });

  final List<ResearchRunInfo>? runs;
  final bool online;
  final bool loading;
  final String? error;
  final Future<void> Function()? onRefresh;
  final Future<void> Function(Map<String, dynamic> body)? onStart;

  /// Buka detail run + laporan (`GET /v1/research/runs/<id>`); payload
  /// heterogen (run + report text) → Map.
  final Future<Map<String, dynamic>?> Function(String runId)? onShowDetail;
  final Widget? surfaceSection;

  @override
  State<ResearchPage> createState() => _ResearchPageState();
}

class _ResearchPageState extends State<ResearchPage> {
  Future<void> _openStartDialog() async {
    final loc = locOf(context);
    final question = TextEditingController();
    var concurrency = 2;
    final started = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(loc.researchStartTitle),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const Key('research-question-field'),
                  controller: question,
                  autofocus: true,
                  maxLines: 3,
                  minLines: 2,
                  decoration: InputDecoration(
                    labelText: loc.researchQuestionLabel,
                    hintText: loc.researchQuestionHint,
                  ),
                ),
                const SizedBox(height: 12),
                Text(loc.researchConcurrencyLabel),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final c in const [1, 2, 3, 4])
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
              key: const Key('research-start-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(loc.researchStartButton),
            ),
          ],
        ),
      ),
    );
    if (started != true) return;
    final q = question.text.trim();
    if (q.isEmpty) return;
    await widget.onStart?.call({
      'question': q,
      'max_concurrency': concurrency,
    });
  }

  Future<void> _openDetail(ResearchRunInfo run) async {
    final loc = locOf(context);
    final entry = await widget.onShowDetail?.call(run.runId);
    if (!mounted) return;
    final report = entry?['report_text'] as String? ??
        entry?['report'] as String? ??
        '';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.researchDetailTitle(run.runId)),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  run.question,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  report.isEmpty ? loc.researchNoReport : report,
                  style: const TextStyle(height: 1.5, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(loc.closeButton),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final runs = widget.runs;
    return Column(
      children: [
        PageHeader(
          title: loc.researchTitle,
          subtitle: loc.researchSubtitle(runs?.length ?? 0),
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
              if (widget.onStart != null)
                FilledButton.icon(
                  key: const Key('research-start-btn'),
                  onPressed: _openStartDialog,
                  icon: const Icon(Icons.play_arrow_outlined),
                  label: Text(loc.researchStartButton),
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
          child: runs == null
              ? StatusViews.empty(context, message: loc.researchEmptyLoading)
              : runs.isEmpty
                  ? StatusViews.empty(
                      context,
                      message: loc.researchEmpty,
                    )
                  : RefreshIndicator(
                      onRefresh: () async => await widget.onRefresh?.call(),
                      child: ListView(
                        padding: const EdgeInsets.only(bottom: 16),
                        children: [
                          for (final run in runs)
                            _ResearchRunCard(
                              run: run,
                              onOpen: () => _openDetail(run),
                            ),
                        ],
                      ),
                    ),
        ),
      ],
    );
  }
}

class _ResearchRunCard extends StatelessWidget {
  const _ResearchRunCard({required this.run, required this.onOpen});

  final ResearchRunInfo run;
  final VoidCallback onOpen;

  Color _statusColor(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    switch (run.status) {
      case 'ok':
        return Colors.green.shade700;
      case 'running':
      case 'planning':
        return scheme.primary;
      default:
        return scheme.error;
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final color = _statusColor(context);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(SimpulTheme.radiusLarge),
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
                            run.question,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'run_id ${run.runId} · '
                          '${run.finishedAt ?? run.startedAt ?? ''}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Semantics(
                      label: 'status: ${run.status}',
                      child: Text(
                        run.status,
                        style: TextStyle(color: color, fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
              if (run.summary != null && run.summary!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  run.summary!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 6),
              Text(
                loc.researchRunStats(
                  run.tokensUsed,
                  run.toolCallCount,
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (run.error != null && run.error!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  run.error!,
                  style: TextStyle(
                    color: context.simpulDanger,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
