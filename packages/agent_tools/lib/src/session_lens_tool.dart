import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

import 'path_safety.dart';

/// Session Lens tool (plugin Hermes-parity): analisis lokal trajectory
/// JSONL yang dihasilkan [TrajectoryLogger] (`data/trajectories/traj-*.jsonl`
/// dengan entri ts/session/input/output/tools/latency_ms/success).
///
/// Murni offline: membaca file JSONL lalu merangkum statistik — total
/// turn, jumlah sesi, success rate, latensi rata-rata, top tools, dan
/// daftar error terakhir. Argumen: `directory` (relatif workspace),
/// `session` (filter id), `last` (batasi N entri terakhir).
class SessionLensTool implements Tool {
  SessionLensTool({this.defaultDirectory = 'data/trajectories'});

  final String defaultDirectory;

  String get name => 'session_lens';

  String get description =>
      'Analyze local trajectory JSONL logs: turn counts, success rate, '
      'average latency, top tools, and recent errors. Fully offline.';

  @override
  ToolSpec get spec => ToolSpec(
        name: name,
        description: description,
        inputSchema: {
          'type': 'object',
          'properties': {
            'directory': {
              'type': 'string',
              'description':
                  'Direktori trajectory relatif workspace (default data/trajectories)',
            },
            'session': {'type': 'string'},
            'last': {'type': 'integer'},
          },
          'required': [],
        },
        risk: 'low',
      );

  ToolResult _err(String message) => ToolResult(
        callId: '',
        content: jsonEncode({'error': message}),
        isError: true,
      );

  /// Satu entri trajectory yang dinormalisasi.
  static ({String session, int? latencyMs, bool success, List<String> tools})
      _parseEntry(Map<String, dynamic> m) {
    return (
      session: m['session'] as String? ?? '',
      latencyMs: m['latency_ms'] as int?,
      success: m['success'] as bool? ?? false,
      tools: (m['tools'] as List<dynamic>?)?.map((e) => '$e').toList() ??
          const [],
    );
  }

  List<Map<String, dynamic>> _loadEntries(String dirPath) {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return const [];
    final files = dir
        .listSync(followLinks: false)
        .whereType<File>()
        .where((f) => f.path.endsWith('.jsonl'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final entries = <Map<String, dynamic>>[];
    for (final f in files) {
      final lines = f.readAsLinesSync();
      for (final line in lines) {
        if (line.trim().isEmpty) continue;
        try {
          final m = jsonDecode(line) as Map<String, dynamic>;
          entries.add(m);
        } catch (_) {
          // Baris korup dilewati; sisanya tetap dianalisis. // best-effort
        }
      }
    }
    return entries;
  }

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    try {
      final requestedDir = (args['directory'] as String?)?.trim() ?? '';
      final dirArg = requestedDir.isEmpty ? defaultDirectory : requestedDir;
      final resolved = PathSafety.resolveInRoot(ctx.workspacePath, dirArg);
      if (resolved == null) {
        return _err('Directory di luar workspace: $dirArg');
      }
      final all = _loadEntries(resolved);
      final sessionFilter = args['session'] as String?;
      var entries = all
          .map(_parseEntry)
          .where((e) => sessionFilter == null || e.session == sessionFilter)
          .toList();
      final last = args['last'] as int?;
      if (last != null && last > 0 && entries.length > last) {
        entries = entries.sublist(entries.length - last);
      }
      if (entries.isEmpty) {
        return ToolResult(
          callId: '',
          content: jsonEncode({
            'total_turns': 0,
            'sessions': 0,
            'message': 'Tidak ada entri trajectory yang cocok',
          }),
          isError: false,
        );
      }
      final sessions = entries.map((e) => e.session).toSet();
      final successCount = entries.where((e) => e.success).length;
      final latencies =
          entries.where((e) => e.latencyMs != null).map((e) => e.latencyMs!);
      final avgLatency = latencies.isEmpty
          ? null
          : latencies.reduce((a, b) => a + b) / latencies.length;
      final toolCounts = <String, int>{};
      for (final e in entries) {
        for (final t in e.tools) {
          toolCounts[t] = (toolCounts[t] ?? 0) + 1;
        }
      }
      final topTools = toolCounts.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final errors = entries
          .where((e) => !e.success)
          .map((e) => {'session': e.session, 'latency_ms': e.latencyMs})
          .take(10)
          .toList();
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'directory': resolved,
          'total_turns': entries.length,
          'sessions': sessions.length,
          'success_rate': successCount / entries.length,
          'avg_latency_ms': avgLatency == null
              ? null
              : (avgLatency * 100).round() / 100,
          'top_tools': [
            for (final t in topTools.take(10))
              {'tool': t.key, 'count': t.value},
          ],
          'recent_errors': errors,
        }),
        isError: false,
      );
    } catch (e) {
      return _err(e.toString());
    }
  }
}
