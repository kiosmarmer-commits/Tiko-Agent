import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;

import 'path_safety.dart';

/// F3 (docs/15 §4) — probe log runtime: aksi `list`/`tail`/`grep` terhadap
/// berkas log di `logsDir` runtime + `runs` (ringkasan run terakhir dari
/// TurnInspector bila runtime menyediakan jatuhkannya). Read-only,
/// fail-closed: path dijail ke [logsDir] via PathSafety (symlink-aware),
/// output dibatasi, tanpa eksekusi.
class LogProbeTool implements Tool {
  LogProbeTool({
    required String logsDir,
    this.recentRuns,
    this.maxFileBytes = 5 * 1024 * 1024,
  }) : logsDir = Directory(logsDir);

  final Directory logsDir;
  final String Function()? recentRuns;
  final int maxFileBytes;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'log_probe',
        description:
            'Probe log runtime (read-only). Aksi: list (daftar berkas log) | '
            'tail (baris terakhir) | grep (cari teks) | runs (ringkasan run '
            'terakhir dari TurnInspector).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'sub': {
              'type': 'string',
              'enum': ['list', 'tail', 'grep', 'runs'],
              'description': 'Default tail.',
            },
            'file': {
              'type': 'string',
              'description':
                  'Nama berkas log relatif logsDir (opsional; default berkas '
                  '.log terbaru).',
            },
            'query': {'type': 'string', 'description': 'Teks untuk aksi grep.'},
            'lines': {
              'type': 'integer',
              'description': 'Baris untuk tail (default 40, maks 200).',
            },
            'level': {
              'type': 'string',
              'enum': ['debug', 'info', 'warn', 'error'],
              'description':
                  'Filter level log (opsional, untuk tail/grep): baris yang '
                  'memuat kata level terkait (mis. ERROR/WARN/INFO/DEBUG) saja.',
            },
            'since': {
              'type': 'string',
              'description':
                  'Filter waktu (opsional, untuk tail/grep): durasi (mis. 15m, '
                  '2h, 1d) atau ISO 8601. Baris tanpa timestamp yang bisa '
                  'diparse tetap ditampilkan (baris lanjutan entry).',
            },
          },
        },
        risk: 'low',
        parallelSafe: true,
        timeoutSec: 15,
        maxOutputChars: 12000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final sub = ((args['sub'] as String?) ?? 'tail').trim();
    switch (sub) {
      case 'list':
        return _list(sub);
      case 'tail':
        return _tailLines(args);
      case 'grep':
        return _grep(args);
      case 'runs':
        final fn = recentRuns;
        if (fn == null) {
          return const ToolResult(
            callId: '',
            content: 'runs tidak tersedia di runtime ini',
            isError: true,
          );
        }
        final out = fn();
        return ToolResult(
          callId: '',
          content: out.isEmpty ? '(belum ada run terekam)' : out,
        );
      default:
        return ToolResult(
          callId: '',
          content: 'sub tidak dikenal: $sub',
          isError: true,
        );
    }
  }

  ToolResult _list(String sub) {
    if (!logsDir.existsSync()) {
      return const ToolResult(callId: '', content: '(logsDir tidak ada)');
    }
    final entries = <String>[];
    try {
      final files = logsDir
          .listSync(followLinks: false)
          .whereType<File>()
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      for (final f in files.take(100)) {
        entries.add('${p.basename(f.path)} (${f.lengthSync()} bytes)');
      }
      if (files.length > 100) {
        entries.add('… ${files.length - 100} berkas lain tidak ditampilkan');
      }
    } on FileSystemException {
      return const ToolResult(callId: '', content: 'gagal membaca logsDir', isError: true);
    }
    return ToolResult(
      callId: '',
      content: entries.isEmpty ? '(tidak ada berkas log)' : entries.join('\n'),
    );
  }

  Future<ToolResult> _tailLines(Map<String, dynamic> args) async {
    var lines = (args['lines'] as num?)?.toInt() ?? 40;
    if (lines < 1) lines = 1;
    if (lines > 200) lines = 200;
    final target = _resolveTarget(args);
    if (target == null) return _gagalTarget();
    final filter = _LogFilter.parse(args, now: DateTime.now());
    final filterError = filter.error;
    if (filterError != null) {
      return ToolResult(callId: '', content: filterError, isError: true);
    }
    try {
      final allLines = await target.readAsLines();
      final filtered =
          allLines.where(filter.accepts).toList(growable: false);
      final out = filtered.length <= lines
          ? filtered
          : filtered.sublist(filtered.length - lines);
      if (out.isEmpty) {
        return const ToolResult(callId: '', content: '(log kosong / tanpa baris lolos filter)');
      }
      return ToolResult(
        callId: '',
        content: out.map((l) => _cut(l, 240)).join('\n'),
      );
    } on FileSystemException {
      return const ToolResult(callId: '', content: 'gagal membaca berkas log', isError: true);
    }
  }

  Future<ToolResult> _grep(Map<String, dynamic> args) async {
    final query = ((args['query'] as String?) ?? '').trim();
    if (query.isEmpty) {
      return const ToolResult(callId: '', content: 'query wajib untuk aksi grep', isError: true);
    }
    if (query.length > 200) {
      return const ToolResult(callId: '', content: 'query maksimal 200 char', isError: true);
    }
    final target = _resolveTarget(args);
    if (target == null) return _gagalTarget();
    final filter = _LogFilter.parse(args, now: DateTime.now());
    final filterError = filter.error;
    if (filterError != null) {
      return ToolResult(callId: '', content: filterError, isError: true);
    }
    final needle = query.toLowerCase();
    final out = <String>[];
    try {
      final lines = await target.readAsLines();
      for (var i = 0; i < lines.length && out.length < 40; i++) {
        if (lines[i].toLowerCase().contains(needle) && filter.accepts(lines[i])) {
          out.add('${i + 1}: ${_cut(lines[i], 240)}');
        }
      }
    } on FileSystemException {
      return const ToolResult(callId: '', content: 'gagal membaca berkas log', isError: true);
    }
    return ToolResult(
      callId: '',
      content: out.isEmpty ? '(tidak ada kecocokan)' : out.join('\n'),
    );
  }

  File? _resolveTarget(Map<String, dynamic> args) {
    final rel = (args['file'] as String?)?.trim() ?? '';
    if (!logsDir.existsSync()) return null;
    if (rel.isEmpty) {
      final files = logsDir.listSync(followLinks: false).whereType<File>().where(
            (f) => f.path.toLowerCase().endsWith('.log'),
          );
      File? newest;
      DateTime? newestTime;
      for (final f in files) {
        final t = f.statSync().modified;
        if (newestTime == null || t.isAfter(newestTime)) {
          newest = f;
          newestTime = t;
        }
      }
      if (newest == null || newest.lengthSync() > maxFileBytes) return null;
      return newest;
    }
    final resolved = PathSafety.resolveInRoot(logsDir.path, rel);
    if (resolved == null) return null;
    final f = File(resolved);
    if (!f.existsSync() || f.lengthSync() > maxFileBytes) return null;
    return f;
  }

  ToolResult _gagalTarget() => const ToolResult(
        callId: '',
        content: 'berkas log tidak ditemukan / di luar logsDir / terlalu besar',
        isError: true,
      );

  static String _cut(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';
}

/// Filter baris log untuk param `level` dan `since` di [LogProbeTool].
/// Parsing timestamp null-tolerant: baris tanpa timestamp yang valid tetap
/// diterima (baris lanjutan entry multiline), kecuali [since] aktif dan
/// format timestamp baris jelas di luar cutoff.
class _LogFilter {
  _LogFilter._(this._levelRe, this._cutoff) : error = null;

  factory _LogFilter.parse(Map<String, dynamic> args, {required DateTime now}) {
    final level = ((args['level'] as String?) ?? '').trim().toLowerCase();
    RegExp? levelRe;
    switch (level) {
      case 'error':
        levelRe = RegExp(r'\b(error|err|severe|fatal|failed)\b', caseSensitive: false);
      case 'warn':
        levelRe = RegExp(r'\b(warn|warning)\b', caseSensitive: false);
      case 'info':
        levelRe = RegExp(r'\binfo\b', caseSensitive: false);
      case 'debug':
        levelRe = RegExp(r'\b(debug|verbose|trace)\b', caseSensitive: false);
      case '':
        break;
      default:
        return _LogFilter._invalid('level tidak dikenal: $level (debug/info/warn/error)');
    }
    final sinceRaw = ((args['since'] as String?) ?? '').trim();
    DateTime? cutoff;
    if (sinceRaw.isNotEmpty) {
      cutoff = _parseSince(sinceRaw, now);
      if (cutoff == null) {
        return _LogFilter._invalid(
          'since tidak valid: $sinceRaw (pakai durasi 15m/2h/1d atau ISO 8601)',
        );
      }
    }
    return _LogFilter._(levelRe, cutoff);
  }

  factory _LogFilter._invalid(String msg) => _LogFilter._err(msg);

  _LogFilter._err(this.error)
      : _levelRe = null,
        _cutoff = null;

  final RegExp? _levelRe;
  final DateTime? _cutoff;

  /// Pesan error param (non-null berarti parameter tidak valid).
  final String? error;

  bool accepts(String line) {
    final re = _levelRe;
    if (re != null && !re.hasMatch(line)) return false;
    final cutoff = _cutoff;
    if (cutoff != null) {
      final ts = _extractTimestamp(line);
      if (ts != null && ts.isBefore(cutoff)) return false;
    }
    return true;
  }

  /// Durasi (`15m`, `2h`, `1d`, kombinasi `1h30m`) atau ISO 8601.
  static DateTime? _parseSince(String raw, DateTime now) {
    final durMatch =
        RegExp(r'^(\d+(?:\.\d+)?)([smhd])$').firstMatch(raw.toLowerCase());
    if (durMatch != null) {
      final v = double.tryParse(durMatch.group(1)!);
      if (v == null) return null;
      switch (durMatch.group(2)!) {
        case 's':
          return now.subtract(Duration(milliseconds: (v * 1000).round()));
        case 'm':
          return now.subtract(Duration(minutes: v.round()));
        case 'h':
          return now.subtract(Duration(minutes: (v * 60).round()));
        case 'd':
          return now.subtract(Duration(hours: (v * 24).round()));
      }
    }
    final combo = RegExp(r'^((\d+)h)?((\d+)m)?((\d+)s)?$').firstMatch(raw.toLowerCase());
    if (combo != null &&
        (combo.group(1) != null || combo.group(3) != null || combo.group(5) != null)) {
      final h = int.tryParse(combo.group(2) ?? '0') ?? 0;
      final m = int.tryParse(combo.group(4) ?? '0') ?? 0;
      final s = int.tryParse(combo.group(6) ?? '0') ?? 0;
      return now.subtract(Duration(hours: h, minutes: m, seconds: s));
    }
    return DateTime.tryParse(raw);
  }

  static final _tsRe = RegExp(
    r'\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})?',
  );

  /// Timestamp pertama pada baris; null bila tidak ada yang bisa diparse.
  static DateTime? _extractTimestamp(String line) {
    if (line.length > 200) line = line.substring(0, 200);
    final m = _tsRe.firstMatch(line);
    if (m == null) return null;
    return DateTime.tryParse(m.group(0)!.replaceFirst(' ', 'T'));
  }
}
