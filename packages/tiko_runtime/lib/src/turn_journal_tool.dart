import 'dart:convert';

import 'package:agent_core/agent_core.dart';

import 'turn_journal.dart';

/// Decorator [ToolExecutor] (A1, docs/35 §2) yang membungkus eksekusi tool
/// dengan jurnal durabel: tulis `begin` sebelum eksekusi dan `end` sesudah —
/// termasuk bila tool melempar exception (dicatat `ok: false` lalu dilempar
/// ulang). Entri bebas-konten; kegagalan jurnal tidak pernah mengubah hasil
/// tool (never-raises di [TurnJournal]).
class JournaledToolExecutor implements ToolExecutor {
  JournaledToolExecutor({required this.inner, required this.journal});

  final ToolExecutor inner;
  final TurnJournal journal;

  @override
  Future<ToolResult> run(ToolCall call, ToolContext ctx) async {
    final journalId = journal.beginTool(
      sessionId: ctx.session.id,
      turnId: call.id,
      call: call,
    );
    final sw = Stopwatch()..start();
    try {
      final result = await inner.run(call, ctx);
      sw.stop();
      journal.endTool(
        id: journalId,
        ok: !result.isError,
        durationMs: sw.elapsedMilliseconds,
        errorKind: result.isError ? 'tool_error' : null,
      );
      return result;
    } catch (e) {
      sw.stop();
      journal.endTool(
        id: journalId,
        ok: false,
        durationMs: sw.elapsedMilliseconds,
        errorKind: e.runtimeType.toString(),
      );
      rethrow;
    }
  }
}

/// Tool `turn_journal` (A1): agent dapat melihat aksi tool yang terputus
/// akibat crash/restart (entri `begin` tanpa `end`) dan menandainya sudah
/// ditinjau. Read-mostly, bebas-konten, risk low.
class TurnJournalTool implements Tool {
  TurnJournalTool(this._journal);

  final TurnJournal _journal;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'turn_journal',
        description:
            'Lihat jurnal eksekusi tool yang durabel: daftar aksi tool yang '
            'terputus karena crash/restart (unfinished) dan riwayat eksekusi '
            'terakhir (recent). Aksi `resume` menandai entri terputus sudah '
            'ditinjau/dilanjutkan. Jurnal tidak menyimpan isi argumen/hasil — '
            'hanya metadata bebas-konten.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['list', 'resume'],
              'description':
                  'list = entri unfinished + recent; resume = tandai id '
                  'unfinished sudah ditinjau',
            },
            'ids': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': 'id entri untuk aksi resume (kosong = semua)',
            },
            'limit': {
              'type': 'integer',
              'description': 'jumlah entri recent (default 20, maks 50)',
            },
          },
          'required': ['action'],
        },
        risk: 'low',
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    const callId = '';
    final action = (args['action'] ?? 'list').toString();
    switch (action) {
      case 'resume':
        final requested = [
          for (final raw in (args['ids'] as List<dynamic>? ?? const []))
            raw.toString(),
        ];
        final pending = _journal.unfinished();
        final ids = requested.isEmpty
            ? [for (final e in pending) e.id]
            : requested.where((id) => pending.any((e) => e.id == id)).toList();
        if (requested.isNotEmpty && ids.length < requested.length) {
          return ToolResult(
            callId: callId,
            isError: true,
            content: 'Sebagian id tidak ditemukan di daftar unfinished. '
                'Id valid: ${[for (final e in pending) e.id].join(', ')}',
          );
        }
        _journal.markResumed(ids);
        return ToolResult(
          callId: callId,
          content: jsonEncode({
            'resumed': ids,
            'remaining_unfinished':
                _journal.unfinished().map((e) => e.toStatusJson()).toList(),
          }),
        );
      case 'list':
        final limitRaw = args['limit'];
        final limit =
            limitRaw is int ? limitRaw.clamp(1, 50) : 20; // deterministik
        return ToolResult(
          callId: callId,
          content: jsonEncode({
            'unfinished':
                _journal.unfinished().map((e) => e.toStatusJson()).toList(),
            'recent':
                _journal.recent(limit).map((e) => e.toStatusJson()).toList(),
          }),
        );
      default:
        return ToolResult(
          callId: callId,
          isError: true,
          content: 'Aksi tidak dikenal: $action (gunakan list|resume)',
        );
    }
  }
}
