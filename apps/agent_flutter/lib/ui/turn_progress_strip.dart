import 'package:flutter/material.dart';

import 'chat_controller.dart';
import '../l10n/generated/app_localizations.dart';
import 'theme.dart';

/// C4 Chat-UX: strip proses turn — spinner + tool aktif ("Menjalankan X…")
/// atau "Menyusun…" saat busy, dengan tombol Stop (pembatalan kooperatif
/// via cancel token runtime — tidak ada jaminan langsung). Setelah turn,
/// jadi ringkasan collapsible: jumlah tool + durasi total + status error.
class TurnProgressStrip extends StatelessWidget {
  const TurnProgressStrip({super.key, required this.chat, this.onUndoTurn});

  final ChatController chat;

  /// R1 (UX agent, Amershi CHI 2019 — easy undo): callback `/undo` GUI.
  /// Null = tombol undo disembunyikan (mis. saat agent busy).
  final VoidCallback? onUndoTurn;

  bool get _turnTouchedFiles => chat.lastTurnTrace.any(
        (t) => t['name'] == 'write_file' || t['name'] == 'patch_file',
      );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final reduceMotion = prefersReducedMotion(context);
    if (chat.busy) {
      final tool = chat.activeTool;
      final label = switch (chat.activityPhase) {
        AgentActivityPhase.submitting => loc.sendingRequest,
        AgentActivityPhase.processing => loc.processingRequest,
        AgentActivityPhase.writing => loc.writingAnswer,
        AgentActivityPhase.tool => chat.activeToolCount > 1
            ? loc.runningToolsParallel(chat.activeToolCount)
            : loc.runningTool(_friendlyToolName(tool ?? '')),
        AgentActivityPhase.approval => loc.waitingApproval,
        AgentActivityPhase.stopping => loc.stopping,
        _ => loc.processingRequest,
      };
      final icon = switch (chat.activityPhase) {
        AgentActivityPhase.submitting => Icons.outbound_rounded,
        AgentActivityPhase.processing => Icons.psychology_alt_outlined,
        AgentActivityPhase.writing => Icons.edit_note_rounded,
        AgentActivityPhase.tool => Icons.build_outlined,
        AgentActivityPhase.approval => Icons.shield_outlined,
        AgentActivityPhase.stopping => Icons.hourglass_top,
        _ => Icons.auto_awesome_outlined,
      };
      return Semantics(
        liveRegion: true,
        label: loc.agentStatus(label),
        child: AnimatedSize(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
            decoration: BoxDecoration(
              color: context.simpulSurfaceHover,
              border: Border(top: BorderSide(color: context.simpulBorder)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (!reduceMotion && !chat.stopRequested)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    AnimatedSwitcher(
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 160),
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(scale: animation, child: child),
                      ),
                      child: Icon(
                        icon,
                        key: ValueKey(chat.activityPhase),
                        size: 18,
                        color: chat.activityPhase == AgentActivityPhase.stopping
                            ? context.simpulWarn
                            : context.simpulAccent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: reduceMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 160),
                        switchInCurve: Curves.easeOut,
                        switchOutCurve: Curves.easeIn,
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.centerLeft,
                          children: [...previous, if (current != null) current],
                        ),
                        child: Text(
                          label,
                          key: ValueKey(label),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: context.simpulMuted,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('btn-chat-stop'),
                      tooltip: chat.stopRequested
                          ? loc.waitingAgentStop
                          : loc.stopAgent,
                      icon: Icon(
                        Icons.stop_circle_outlined,
                        size: 20,
                        color: context.simpulDanger,
                      ),
                      onPressed: chat.stopRequested ? null : chat.stop,
                    ),
                  ],
                ),
                if (chat.lastTurnTrace.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(
                      left: 26,
                      right: 8,
                      bottom: 4,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          for (final step in chat.lastTurnTrace.reversed.take(
                            4,
                          ))
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  step['status'] == 'running'
                                      ? Icons.more_horiz_rounded
                                      : step['is_error'] == true
                                      ? Icons.error_outline
                                      : Icons.check_circle_outline,
                                  size: 13,
                                  color: step['status'] == 'running'
                                      ? context.simpulAccent
                                      : step['is_error'] == true
                                      ? context.simpulDanger
                                      : context.simpulMuted,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _friendlyToolName('${step['name']}'),
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: context.simpulMuted,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    if (chat.lastTurnTrace.isEmpty) return const SizedBox.shrink();
    final errCount = chat.lastTurnTrace
        .where((t) => t['is_error'] == true)
        .length;
    final totalMs = chat.lastTurnTrace.fold<int>(
      0,
      (s, t) => s + ((t['duration_ms'] as num?)?.toInt() ?? 0),
    );
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: const Key('strip-turn-summary'),
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        dense: true,
        title: Text(
          '${loc.turnSummaryTitle(
            chat.lastTurnTrace
                .where(
                  (t) => t['status'] == 'complete' || t['status'] == 'failed',
                )
                .length,
            (totalMs / 1000).toStringAsFixed(1),
          )}'
          '${errCount > 0 ? ' · $errCount error' : ''}',
          style: TextStyle(fontSize: 12, color: context.simpulMuted),
        ),
        children: [
          if (_turnTouchedFiles && onUndoTurn != null)
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                key: const Key('btn-turn-undo'),
                tooltip: loc.undoTurnTooltip,
                icon: Icon(Icons.undo, size: 18, color: context.simpulMuted),
                onPressed: onUndoTurn,
              ),
            ),
          for (final t in chat.lastTurnTrace)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Icon(
                    t['is_error'] == true
                        ? Icons.error_outline
                        : t['status'] == 'interrupted'
                        ? Icons.pause_circle_outline
                        : Icons.check_circle_outline,
                    size: 14,
                    color: t['is_error'] == true
                        ? context.simpulDanger
                        : t['status'] == 'interrupted'
                        ? context.simpulWarn
                        : context.simpulMuted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${t['name']}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontFamily: 'monospace',
                          ),
                        ),
                        if ('${t['path'] ?? ''}'.isNotEmpty)
                          Text(
                            '${t['path'] ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontFamily: 'monospace',
                              color: context.simpulMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    '${t['duration_ms']} ms',
                    style: TextStyle(fontSize: 11, color: context.simpulMuted),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

String _friendlyToolName(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty) return 'tool';
  return value
      .replaceAll('_', ' ')
      .replaceAll('-', ' ')
      .split(' ')
      .where((part) => part.isNotEmpty)
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
      .join(' ');
}
