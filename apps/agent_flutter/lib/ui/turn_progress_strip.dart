import 'dart:async';

import 'package:flutter/material.dart';

import 'chat_controller.dart';
import '../l10n/generated/app_localizations.dart';
import 'theme.dart';
import 'tool_output_tail.dart';
import 'activity/activity_glyph.dart';
import 'activity/live_trace_timeline.dart';
import 'activity/shimmer_text.dart';
import 'activity/tool_activity_kind.dart';

/// C4 Chat-UX + UI-UX-M1 + laporan UI/UX (Grok, Des 2026): strip proses
/// turn kini SATU BARIS — "Bekerja 6 dtk · 3 alat" (elapsed + jumlah tool),
/// detail (progres k/N, garis langkah, chip tool dengan path & durasi)
/// dilipat di belakang toggle. Tetap ada tombol Stop, Semantics live region,
/// ikon kontekstual per kategori tool (P3), dan ringkasan collapsible
/// pasca-turn dengan undo. Durasi memakai token [TikoMotion]; animasi diam
/// saat reduce-motion (WCAG 2.3.3).
class TurnProgressStrip extends StatefulWidget {
  const TurnProgressStrip({super.key, required this.chat, this.onUndoTurn});

  final ChatController chat;

  /// R1 (UX agent, Amershi CHI 2019 — easy undo): callback /undo GUI.
  /// Null = tombol undo disembunyikan (mis. saat agent busy).
  final VoidCallback? onUndoTurn;

  @override
  State<TurnProgressStrip> createState() => _TurnProgressStripState();
}

class _TurnProgressStripState extends State<TurnProgressStrip> {
  Timer? _elapsedTick;
  bool _detailOpen = false;

  @override
  void initState() {
    super.initState();
    widget.chat.addListener(_onChatChanged);
    _syncElapsedTick();
  }

  @override
  void didUpdateWidget(covariant TurnProgressStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chat != widget.chat) {
      oldWidget.chat.removeListener(_onChatChanged);
      widget.chat.addListener(_onChatChanged);
    }
    _syncElapsedTick();
  }

  @override
  void dispose() {
    widget.chat.removeListener(_onChatChanged);
    _elapsedTick?.cancel();
    super.dispose();
  }

  void _onChatChanged() {
    if (!mounted) return;
    _syncElapsedTick();
    setState(() {});
  }

  /// P2 (UX agent): timer 1 detik hanya saat turn berjalan supaya chip
  /// elapsed hidup tanpa rebuild saat idle.
  void _syncElapsedTick() {
    final needTick = widget.chat.busy && widget.chat.busySince != null;
    if (needTick && _elapsedTick == null) {
      _elapsedTick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!needTick && _elapsedTick != null) {
      _elapsedTick!.cancel();
      _elapsedTick = null;
    }
  }

  bool get _turnTouchedFiles => widget.chat.lastTurnTrace.any(
        (t) => const {
          'write_file',
          'patch_file',
          'delete_file',
          'move_copy',
        }.contains(t['name']),
      );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final chat = widget.chat;
    final reduceMotion = prefersReducedMotion(context);
    if (chat.busy) {
      final tool = chat.activeTool;
      final toolCount = chat.activeToolCount > 0
          ? chat.activeToolCount
          : chat.lastTurnTrace.where((t) => t['status'] == 'running').length;
      final elapsedSec = chat.busySince == null
          ? null
          : DateTime.now().difference(chat.busySince!).inSeconds;
      // Laporan Grok: proses = satu baris "Bekerja 6 dtk · 3 alat".
      // Tanpa angka (belum ada busySince), jatuh ke label fase.
      final hasSummary = elapsedSec != null;
      // Sourcery: fase approval/stopping tetap pakai label fase — jangan
      // dilaporkan sebagai "Bekerja…" saat menunggu izin atau berhenti.
      final label = hasSummary &&
              chat.activityPhase != AgentActivityPhase.approval &&
              chat.activityPhase != AgentActivityPhase.stopping
          ? loc.chatWorkingSummary(elapsedSec, toolCount)
          : switch (chat.activityPhase) {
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
        // P3: ikon tool mengikuti kategori tool aktif, bukan ikon generik.
        AgentActivityPhase.tool => toolIconFor(tool),
        AgentActivityPhase.approval => Icons.shield_outlined,
        AgentActivityPhase.stopping => Icons.hourglass_top,
        _ => Icons.auto_awesome_outlined,
      };
      final ToolActivityKind? activityKind = switch (chat.activityPhase) {
        AgentActivityPhase.tool => toolActivityKindFor(tool),
        AgentActivityPhase.approval => ToolActivityKind.approval,
        _ => null,
      };
      return Semantics(
        liveRegion: true,
        label: loc.agentStatus(label),
        child: AnimatedSize(
          duration: reduceMotion ? Duration.zero : TikoMotion.durationMd,
          curve: TikoMotion.easeOut,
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
                    if (!reduceMotion &&
                  !chat.stopRequested &&
                  _stripShowsSpinner(chat.activityPhase))
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    AnimatedSwitcher(
                      duration:
                          reduceMotion ? Duration.zero : TikoMotion.durationSm,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(scale: animation, child: child),
                      ),
                      child: activityKind != null
                    ? ActivityGlyph(
                        activityKind,
                        key: ValueKey('strip-glyph-${activityKind.name}'),
                        size: 18,
                        color: context.simpulAccent,
                        animate: !reduceMotion,
                      )
                    : Icon(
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
                      child: chat.activityPhase == AgentActivityPhase.processing
                    ? ShimmerText(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        active: !reduceMotion,
                        baseColor: context.simpulMuted,
                        style: const TextStyle(
                          fontSize: 12,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      )
                    : Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: context.simpulMuted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    // UI-UX (docs/109): detik per-tool yang sedang berjalan —
                    // durasi ms baru muncul setelah selesai; tanpa ini tool
                    // yang menggantung tak bisa dibedakan dari yang normal.
                    if (chat.activityPhase == AgentActivityPhase.tool &&
                        tool != null &&
                        chat.activeToolSince != null)
                      Text(
                        loc.chatToolElapsed(
                          _friendlyToolName(tool),
                          DateTime.now()
                              .difference(chat.activeToolSince!)
                              .inSeconds,
                        ),
                        key: const Key('strip-tool-elapsed'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: context.simpulMuted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    // UI-UX (docs/110): chip server MCP saat tool MCP
                    // berjalan — id nyata dari nama tool (bukan simulasi),
                    // dot statis berwarna aksen. Crossfade antar server.
                    AnimatedSwitcher(
                      duration:
                          reduceMotion ? Duration.zero : TikoMotion.durationSm,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: child,
                      ),
                      child: chat.activeMcpServer == null
                          ? const SizedBox.shrink(
                              key: ValueKey('strip-mcp-server-none'))
                          : Container(
                              key: ValueKey(
                                  'strip-mcp-server-${chat.activeMcpServer}'),
                              margin: const EdgeInsets.only(right: 8),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: context.simpulSurfaceHover,
                                borderRadius: BorderRadius.circular(999),
                                border:
                                    Border.all(color: context.simpulBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: context.simpulAccent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    loc.chatMcpServer(chat.activeMcpServer!),
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: context.simpulMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                    ),
                    // Laporan Grok: detail dilipat — satu toggle kecil.
                    if (hasSummary)
                      IconButton(
                        key: const Key('strip-detail-toggle'),
                        tooltip: _detailOpen ? loc.stripDetailHide : loc.stripDetailShow,
                        icon: AnimatedRotation(
                          turns: _detailOpen ? 0.5 : 0,
                          duration:
                              reduceMotion ? Duration.zero : TikoMotion.durationSm,
                          child: Icon(
                            Icons.expand_more_rounded,
                            size: 18,
                            color: context.simpulMuted,
                          ),
                        ),
                        onPressed: () => setState(() => _detailOpen = !_detailOpen),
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
                // Detail dilipat: AnimatedSwitcher hanya membangun anak aktif.
                // (AnimatedCrossFade mempertahankan kedua anak di tree sehingga
                // chip tool "Read File" tetap ditemukan finder meski terlipat.)
                AnimatedSwitcher(
                  duration: reduceMotion ? Duration.zero : TikoMotion.durationSm,
                  switchInCurve: TikoMotion.easeOut,
                  switchOutCurve: TikoMotion.easeOut,
                  transitionBuilder: (child, animation) =>
                      FadeTransition(opacity: animation, child: child),
                  child: _detailOpen
                      ? KeyedSubtree(
                          key: const ValueKey('strip-detail-open'),
                          child: _buildDetail(context, loc, chat, reduceMotion),
                        )
                      : const SizedBox(
                          width: double.infinity,
                          key: ValueKey('strip-detail-closed'),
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
        // UI-UX (docs/109): penutup turn — ikon hasil (✓ sukses / ✗ error)
        // morph halus via AnimatedSwitcher, melengkapi loop umpan balik.
        leading: AnimatedSwitcher(
          duration: prefersReducedMotion(context)
              ? Duration.zero
              : TikoMotion.durationSm,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(scale: animation, child: child),
          ),
          child: Icon(
            errCount > 0 ? Icons.error_outline : Icons.check_circle_outline,
            key: ValueKey(errCount > 0),
            size: 16,
            color: errCount > 0
                ? Theme.of(context).colorScheme.error
                : context.simpulSuccess,
          ),
        ),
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
          if (_turnTouchedFiles && widget.onUndoTurn != null)
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                key: const Key('btn-turn-undo'),
                tooltip: loc.undoTurnTooltip,
                icon: Icon(Icons.undo, size: 18, color: context.simpulMuted),
                onPressed: widget.onUndoTurn,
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
                  // P3: ikon kategori tool pada ringkasan juga.
                  Icon(
                    toolIconFor('${t['name']}'),
                    size: 12,
                    color: context.simpulMuted,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${t['name']}',
                          style: TikoTheme.mono.copyWith(
                            fontSize: 11,
                            color: context.simpulMuted,
                          ),
                        ),
                        if ('${t['path'] ?? ''}'.isNotEmpty)
                          Text(
                            '${t['path'] ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TikoTheme.mono.copyWith(
                              fontSize: 10,
                              color: context.simpulMuted,
                            ),
                          ),
                        // UI-UX (docs/110): sublabel server MCP pada
                        // ringkasan — dot sukses/error dari is_error nyata.
                        if (mcpServerIdFromToolName('${t['name']}')
                            case final String mcpServer)
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 5,
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: t['is_error'] == true
                                        ? context.simpulDanger
                                        : context.simpulSuccess,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  loc.chatMcpServer(mcpServer),
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: context.simpulMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        // UI-UX (docs/115): ekor output tersanitasi — data
                        // nyata frame `chat.tool`, fail-open daemon lama.
                        if ('${t['output_tail'] ?? ''}'.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: ToolOutputTail(
                              tail: '${t['output_tail']}',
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

  /// Detail yang dilipat: progres determinate k/N (atau sweep), garis
  /// langkah, dan chip tool dengan path + durasi (P1-P3 + rekomendasi
  /// durasi per tool).
  Widget _buildDetail(
    BuildContext context,
    AppLocalizations loc,
    ChatController chat,
    bool reduceMotion,
  ) {
    final toolElapsed = chat.activeToolSince == null
        ? 0
        : DateTime.now().difference(chat.activeToolSince!).inSeconds;
    final detail = <Widget>[
      _buildProgressAugmentation(context, loc, chat, reduceMotion),
      _buildStepLine(context, loc, chat),
      // UI-UX (docs/109): hint jujur untuk tool lari lama (>10 dtk) —
      // membedakan "berjalan normal" dari "hang" tanpa mengklaim output.
      if (chat.activityPhase == AgentActivityPhase.tool && toolElapsed >= 10)
        Padding(
          padding: const EdgeInsets.only(left: 26, right: 8, bottom: 2),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              loc.chatToolStillRunning,
              style: TextStyle(
                fontSize: 10,
                fontStyle: FontStyle.italic,
                color: context.simpulMuted,
              ),
            ),
          ),
        ),
    ];
    if (chat.lastTurnTrace.isNotEmpty) {
      detail.add(
        Padding(
          padding: const EdgeInsets.only(left: 26, right: 8, bottom: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: LiveTraceTimeline(
                steps: _traceSteps(chat.lastTurnTrace),
                animate: !reduceMotion,
                accentColor: context.simpulAccent,
                mutedColor: context.simpulMuted,
                dangerColor: context.simpulDanger,
                warnColor: context.simpulWarn,
              ),
          ),
        ),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: detail);
  }

  /// P2 (UX agent): progres determinate k/N bila daemon mengirim frame
  /// \`chat.toolProgress\`; selain itu augmentasi sorotan bergerak pelan
  /// (Harrison CHI 2010) — tanpa klaim progres palsu, tanpa animasi saat
  /// reduce-motion.
  Widget _buildProgressAugmentation(
    BuildContext context,
    AppLocalizations loc,
    ChatController chat,
    bool reduceMotion,
  ) {
    final done = chat.activeProgressDone;
    final total = chat.activeProgressTotal ?? 0;
    if (done != null && total > 0) {
      return Padding(
        padding: const EdgeInsets.only(left: 26, right: 8, top: 4, bottom: 2),
        child: Row(
          children: [
            Expanded(
              child: LinearProgressIndicator(
                value: (done / total).clamp(0.0, 1.0),
                minHeight: 2,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              loc.chatProgressRatio(done, total),
              style: TextStyle(fontSize: 10, color: context.simpulMuted),
            ),
          ],
        ),
      );
    }
    if (reduceMotion || chat.stopRequested) return const SizedBox.shrink();
    return const Padding(
      padding: EdgeInsets.only(left: 26, right: 8, top: 4),
      child: _SweepAugmentation(),
    );
  }

  /// P1 (UX agent): garis langkah turn — narasi ringkas apa yang sudah
  /// dikerjakan agent sehingga proses tidak terasa kotak hitam.
  Widget _buildStepLine(
    BuildContext context,
    AppLocalizations loc,
    ChatController chat,
  ) {
    final segments = turnStepSegments(chat.lastTurnTrace, loc);
    final line = segments.isEmpty
        ? (chat.activityPhase == AgentActivityPhase.processing
            ? loc.chatStepThinking
            : '')
        : segments.take(3).join(' · ');
    if (line.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: 26, right: 8, top: 2, bottom: 2),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          line,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 10, color: context.simpulMuted),
        ),
      ),
    );
  }
}

/// P2 (UX agent): augmentasi progress indeterminate ala Harrison CHI 2010 —
/// sorotan lembut menyapu dengan easing decelerate agar tunggu pasif terasa
/// lebih pendek tanpa mengklaim progres palsu.
class _SweepAugmentation extends StatefulWidget {
  const _SweepAugmentation();

  @override
  State<_SweepAugmentation> createState() => _SweepAugmentationState();
}

class _SweepAugmentationState extends State<_SweepAugmentation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: TikoMotion.durationSweep,
  );

  @override
  void initState() {
    super.initState();
    _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = context.simpulAccent.withValues(alpha: 0.28);
    return SizedBox(
      height: 2,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final eased = TikoMotion.easeOut.transform(_controller.value);
          return Align(
            alignment: Alignment(-1 + 2 * eased, 0),
            child: FractionallySizedBox(
              widthFactor: 0.45,
              child: Container(height: 2, color: color),
            ),
          );
        },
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

// --- P3: kategori tool -> ikon kontekstual ---

bool _isWriteTool(String name) => isWriteToolName(name);
bool _isFileTool(String name) => isFileToolName(name);
bool _isWebTool(String name) => isWebToolName(name);
bool _isShellTool(String name) => isShellToolName(name);
bool _isMemoryTool(String name) => isMemoryToolName(name);
bool _isMcpTool(String name) => isMcpToolName(name);

/// P3 (UX agent): pemetaan kategori tool -> ikon kontekstual supaya chip
/// proses terbaca sekilas (recognition over recall, Nielsen).
IconData toolIconFor(String? raw) {
  final name = (raw ?? '').toLowerCase();
  if (_isWriteTool(name)) return Icons.edit_note_rounded;
  // MCP dicek sebelum file: nama seperti 'mcp_github_list' mengandung
  // 'list' sehingga kalau dicek belakangan tertangkap _isFileTool.
  if (_isMcpTool(name)) return Icons.extension_outlined;
  if (_isFileTool(name)) return Icons.description_outlined;
  if (_isWebTool(name)) return Icons.travel_explore_outlined;
  if (_isShellTool(name)) return Icons.terminal_outlined;
  if (_isMemoryTool(name)) return Icons.psychology_outlined;
  return Icons.build_outlined;
}

/// P2/P3: potong path panjang ke segmen terakhir agar chip tetap ramping.
String _clipPath(String path) {
  final value = path.trim();
  if (value.length <= 24) return value;
  final segments = value.split('/');
  return segments.length > 1 ? '…/${segments.last}' : '…$value';
}

/// P1 (UX agent): ubah trace turn menjadi segmen narasi berhitung, mis.
/// "2 file dibaca · 1 pencarian web" — progres agent jadi terbaca.
List<String> turnStepSegments(
  List<Map<String, dynamic>> trace,
  AppLocalizations loc,
) {
  int count(bool Function(String name) match) => trace
      .where((t) => t['is_error'] != true && match('${t['name']}'.toLowerCase()))
      .length;
  final segments = <String>[];
  void add(int n, String Function(int) fmt) {
    if (n > 0) segments.add(fmt(n));
  }

  add(count(_isFileTool), loc.chatStepReadFiles);
  add(count(_isWriteTool), loc.chatStepWriteFiles);
  add(count(_isWebTool), loc.chatStepWebSearch);
  add(count(_isShellTool), loc.chatStepShell);
  add(count(_isMemoryTool), loc.chatStepMemory);
  add(count(_isMcpTool), loc.chatStepMcp);
  return segments;
}

/// AV-010: spinner 14 px diganti shimmer atau glyph pada fase processing, tool,
/// dan approval; tetap pada fase lain (submitting, writing, dst.).
bool _stripShowsSpinner(AgentActivityPhase phase) =>
    phase != AgentActivityPhase.processing &&
    phase != AgentActivityPhase.tool &&
    phase != AgentActivityPhase.approval;

/// AV-030: ubah entri lastTurnTrace menjadi baris timeline. Nama ramah dan
/// path dipotong dengan fungsi yang sudah ada di berkas ini.
List<TraceStep> _traceSteps(List<Map<String, dynamic>> trace) {
  return [
    for (var i = 0; i < trace.length; i++)
      TraceStep(
        id: '$i-${trace[i]['name']}',
        label: _friendlyToolName('${trace[i]['name']}'),
        kind: toolActivityKindFor('${trace[i]['name']}'),
        status: switch ('${trace[i]['status']}') {
          'running' => TraceStepStatus.running,
          'interrupted' => TraceStepStatus.interrupted,
          'failed' => TraceStepStatus.failed,
          _ => trace[i]['is_error'] == true
              ? TraceStepStatus.failed
              : TraceStepStatus.complete,
        },
        path: '${trace[i]['path'] ?? ''}'.isEmpty
            ? null
            : _clipPath('${trace[i]['path']}'),
        durationMs: (trace[i]['duration_ms'] as num?)?.toInt(),
      ),
  ];
}
