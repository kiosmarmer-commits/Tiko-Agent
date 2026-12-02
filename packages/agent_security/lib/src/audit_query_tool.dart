import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;

/// `audit_log` — query JSONL audit trail harian (hasil [AuditLog.log]) yang
/// tersimpan di [directory] sebagai `audit-YYYYMMDD.jsonl`. Read-only,
/// fail-closed: hanya berkas dengan pola nama itu yang dibaca, output
/// dibatasi, field secret sudah diredact saat penulisan oleh redactor.
///
/// Filter: `tool`, `session`, `verdict`, `since` (ISO 8601 / durasi Nm/Nh/Nd),
/// `limit` (default 50, maks 500, urutan terbaru dulu).
class AuditQueryTool implements Tool {
  AuditQueryTool({required String directory, this.maxFileBytes = 16 * 1024 * 1024})
      : directory = Directory(directory);

  final Directory directory;
  final int maxFileBytes;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'audit_log',
        description:
            'Query jejak audit tool-call (JSONL harian). Filter: tool, '
            'session, verdict, since, limit. Read-only, secret sudah diredact.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'tool': {
              'type': 'string',
              'description': 'Filter nama tool (substring, case-insensitive).',
            },
            'session': {
              'type': 'string',
              'description': 'Filter session id (substring).',
            },
            'verdict': {
              'type': 'string',
              'description': 'Filter verdict persis (mis. allow/deny/ask).',
            },
            'since': {
              'type': 'string',
              'description': 'ISO 8601 atau durasi (15m/2h/1d).',
            },
            'limit': {
              'type': 'integer',
              'description': 'Maks entri (default 50, maks 500).',
            },
          },
        },
        risk: 'low',
        parallelSafe: true,
        maxOutputChars: 30000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    var limit = (args['limit'] as num?)?.toInt() ?? 50;
    if (limit < 1) limit = 1;
    if (limit > 500) limit = 500;

    final toolFilter =
        ((args['tool'] as String?) ?? '').trim().toLowerCase();
    final sessionFilter =
        ((args['session'] as String?) ?? '').trim().toLowerCase();
    final verdictFilter =
        ((args['verdict'] as String?) ?? '').trim().toLowerCase();
    final sinceRaw = ((args['since'] as String?) ?? '').trim();
    DateTime? cutoff;
    if (sinceRaw.isNotEmpty) {
      cutoff = _parseSince(sinceRaw, DateTime.now());
      if (cutoff == null) {
        return ToolResult(
          callId: '',
          content:
              'error: since tidak valid: $sinceRaw (pakai ISO 8601 atau 15m/2h/1d)',
          isError: true,
        );
      }
    }

    final files = <File>[];
    try {
      if (!directory.existsSync()) {
        return const ToolResult(
            callId: '', content: '(belum ada audit log)');
      }
      for (final e in directory.listSync(followLinks: false)) {
        final name = p.basename(e.path);
        if (e is File &&
            name.startsWith('audit-') &&
            name.endsWith('.jsonl') &&
            e.lengthSync() <= maxFileBytes) {
          files.add(e);
        }
      }
    } on FileSystemException {
      return const ToolResult(
          callId: '', content: 'error: gagal membaca direktori audit', isError: true);
    }
    if (files.isEmpty) {
      return const ToolResult(callId: '', content: '(belum ada audit log)');
    }
    // Nama file audit-YYYYMMDD.jsonl → urut menurun (terbaru dulu).
    files.sort((a, b) => p.basename(b.path).compareTo(p.basename(a.path)));

    final out = <Map<String, dynamic>>[];
    for (final f in files) {
      if (out.length >= limit) break;
      List<String> lines;
      try {
        lines = f.readAsLinesSync();
      } on FileSystemException {
        continue; // best-effort: berkas terkunci/rotasi, lewati
      }
      for (var i = lines.length - 1; i >= 0 && out.length < limit; i--) {
        final line = lines[i];
        if (line.trim().isEmpty) continue;
        Map<String, dynamic> entry;
        try {
          final decoded = jsonDecode(line);
          if (decoded is! Map<String, dynamic>) continue;
          entry = decoded;
        } on FormatException {
          continue; // best-effort: baris korup diabaikan
        }
        final ts = DateTime.tryParse('${entry['ts'] ?? ''}');
        if (cutoff != null && (ts == null || ts.isBefore(cutoff))) continue;
        if (toolFilter.isNotEmpty &&
            !('${entry['tool'] ?? ''}'.toLowerCase().contains(toolFilter))) {
          continue;
        }
        if (sessionFilter.isNotEmpty &&
            !('${entry['session'] ?? ''}'.toLowerCase().contains(sessionFilter))) {
          continue;
        }
        if (verdictFilter.isNotEmpty &&
            '${entry['verdict'] ?? ''}'.toLowerCase() != verdictFilter) {
          continue;
        }
        out.add(entry);
      }
    }
    if (out.isEmpty) {
      return const ToolResult(
          callId: '', content: '(tidak ada entri audit cocok)');
    }
    return ToolResult(
      callId: '',
      content: jsonEncode({
        'count': out.length,
        'entries': out,
      }),
    );
  }

  /// Durasi (`15m`/`2h`/`1d`) atau ISO 8601; null bila tidak valid.
  static DateTime? _parseSince(String raw, DateTime now) {
    final m = RegExp(r'^(\d+)([smhd])$').firstMatch(raw.toLowerCase());
    if (m != null) {
      final v = int.tryParse(m.group(1)!);
      if (v == null) return null;
      return switch (m.group(2)!) {
        's' => now.subtract(Duration(seconds: v)),
        'm' => now.subtract(Duration(minutes: v)),
        'h' => now.subtract(Duration(hours: v)),
        _ => now.subtract(Duration(days: v)),
      };
    }
    return DateTime.tryParse(raw);
  }
}
