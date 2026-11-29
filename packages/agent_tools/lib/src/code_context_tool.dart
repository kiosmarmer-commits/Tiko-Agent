import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;

import 'path_safety.dart';

/// F2 (docs/15 §3) — repo map + pencarian simbol tanpa dependensi LSP.
/// Parser regex sederhana per bahasa (class/mixin/enum/extension + top-level
/// function Dart; def/class Python; function/class JS-TS) di atas workspace;
/// `find` = definisi, `refs` = referensi word-boundary. Read-only, stateless
/// (pindai ulang tiap panggilan agar selalu segar), guard batas file/ukuran.
/// R6-lite (docs/22 §3) — action `graph`: call-edge graph deterministik
/// (pemanggil → callee berdasarkan identifier yang cocok dengan definisi
/// di workspace). Heuristik regex, BUKAN AST — hasil bisa berisi noise;
/// batas region/callee/edge dijaga agar output bounded.
class CodeContextTool implements Tool {
  CodeContextTool({
    required this.workspaceRoot,
    this.maxFiles = 2000,
    this.maxFileSize = 256 * 1024,
  });

  /// R6-lite — batas heuristik call-edge graph (bounded, fail-soft).
  static const int maxRegionLines = 200;
  static const int maxCalleesPerCaller = 12;
  static const int maxNames = 5000;
  static const int maxEdgesOut = 500;

  final String workspaceRoot;
  final int maxFiles;
  final int maxFileSize;

  static const _junkDirs = {
    '.git',
    '.dart_tool',
    'node_modules',
    'build',
    '.idea',
    '.vscode',
    '__pycache__',
    'ephemeral',
  };
  static const _codeExts = {
    '.dart',
    '.py',
    '.js',
    '.ts',
    '.jsx',
    '.tsx',
    '.go',
    '.rs',
    '.java',
    '.kt',
  };

  static final _symbolPatterns = [
    RegExp(r'^\s*(?:abstract\s+)?(?:class|mixin|enum|extension)\s+([_a-zA-Z$][\w$]*)'),
    RegExp(r'^[\w<>?,\s\[\]]+?\s+([_a-zA-Z$][\w$]*)\s*\([^;]*\)\s*(?:async\s*)?\{$'),
    RegExp(r'^\s*def\s+(?:async\s+)?([_a-zA-Z$][\w$]*)\s*\('),
    RegExp(r'^\s*class\s+([_a-zA-Z$][\w$]*)[\s:(]'),
    RegExp(r'^\s*(?:async\s+)?function\s+([_a-zA-Z$][\w$]*)\s*\('),
  ];

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'code_context',
        description:
            'Repo map: daftar simbol kode (class/fungsi), cari definisi/referensi '
            'simbol, atau call-edge graph (siapa memanggil siapa) di workspace. '
            'Read-only. action: "map"|"find"|"refs"|"graph".',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'description': 'map (default) | find | refs | graph',
            },
            'symbol': {
              'type': 'string',
              'description':
                  'Nama simbol untuk find/refs, mis. "AgentLoop"; '
                  'opsional untuk graph (kosong = semua edge)',
            },
            'path': {
              'type': 'string',
              'description': 'Batasi pindai ke subdirektori (default ".")',
            },
            'limit': {
              'type': 'integer',
              'description': 'Maksimum hasil (default 20, maks 50).',
            },
          },
        },
        risk: 'low',
        parallelSafe: true,
        timeoutSec: 60,
        maxOutputChars: 20000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = ((args['action'] as String?) ?? 'map').trim();
    final rel = (args['path'] as String?)?.trim() ?? '.';
    var limit = (args['limit'] as num?)?.toInt() ?? 20;
    if (limit < 1) limit = 1;
    if (limit > 50) limit = 50;

    final resolvedPath = PathSafety.resolveInRoot(workspaceRoot, rel);
    if (resolvedPath == null) {
      return const ToolResult(
        callId: '',
        content: 'Path di luar workspace',
        isError: true,
      );
    }
    final resolved = Directory(resolvedPath);
    if (!resolved.existsSync()) {
      return ToolResult(
        callId: '',
        content: 'Path tidak ada: $rel',
        isError: true,
      );
    }

    final files = _collectFiles(resolved.path);
    if (action == 'map') {
      final buffer = StringBuffer('repo_map: ${files.length} file kode\n');
      var hits = 0;
      for (final f in files) {
        for (final hit in _symbolsOf(f)) {
          if (hits >= limit * 4) break;
          buffer.writeln(hit);
          hits++;
        }
      }
      if (hits == 0) buffer.writeln('(tidak ada simbol ditemukan)');
      return ToolResult(callId: '', content: buffer.toString().trim());
    }

    if (action != 'find' && action != 'refs' && action != 'graph') {
      return ToolResult(
        callId: '',
        content: 'action tidak dikenal: "$action" (map|find|refs|graph)',
        isError: true,
      );
    }

    final symbol = (args['symbol'] as String?)?.trim() ?? '';
    if (action == 'graph') {
      if (symbol.isNotEmpty && !_symbolNameOk.hasMatch(symbol)) {
        return const ToolResult(
          callId: '',
          content: 'symbol tidak valid (helar 1-128, tanpa simbol khusus)',
          isError: true,
        );
      }
      return _graph(files, symbol, limit);
    }
    if (symbol.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'Wajib "symbol" untuk action find/refs',
        isError: true,
      );
    }
    if (!_symbolNameOk.hasMatch(symbol)) {
      return const ToolResult(
        callId: '',
        content: 'symbol tidak valid (helar 1-128, tanpa simbol khusus)',
        isError: true,
      );
    }
    final matcher = RegExp(r'\b' + RegExp.escape(symbol) + r'\b');
    final buffer = StringBuffer();
    var count = 0;
    for (final f in files) {
      if (count >= limit) break;
      try {
        final lines = File(f).readAsLinesSync();
        for (var i = 0; i < lines.length && count < limit; i++) {
          final isDef = action == 'find' && _isDefinition(lines[i], symbol);
          final isRef = action == 'refs' && matcher.hasMatch(lines[i]);
          if (isDef || isRef) {
            final relPath = p.relative(f, from: workspaceRoot);
            buffer.writeln('$relPath:${i + 1}: ${_trim(lines[i], 160)}');
            count++;
          }
        }
      } on FileSystemException {
        continue;
      }
    }
    if (count == 0) {
      return ToolResult(
        callId: '',
        content: 'tidak ada ${action == 'find' ? 'definisi' : 'referensi'} "$symbol"',
      );
    }
    return ToolResult(callId: '', content: buffer.toString().trim());
  }

  static final _symbolNameOk = RegExp(r'^[_a-zA-Z$][\w$]{0,127}$');

  /// R6-lite — call-edge graph deterministik: pass 1 kumpulkan definisi
  /// (nama -> lokasi pertama), pass 2 telusuri region tiap definisi
  /// (baris definisi .. definisi berikutnya, cap [maxRegionLines]) dan
  /// catat identifier yang cocok dengan nama definisi lain sebagai edge
  /// caller -> callee. Heuristik regex (bukan AST) — noise mungkin;
  /// output bounded oleh [maxCalleesPerCaller]/[maxEdgesOut]/[limit].
  Future<ToolResult> _graph(List<String> files, String symbol, int limit) async {
    final defLocation = <String, String>{};
    final fileLines = <String, List<String>>{};
    final fileDefs = <String, List<(int, String)>>{};
    for (final f in files) {
      List<String> lines;
      try {
        lines = File(f).readAsLinesSync();
      } on FileSystemException {
        continue;
      }
      fileLines[f] = lines;
      final defs = <(int, String)>[];
      for (var i = 0; i < lines.length; i++) {
        String? name;
        for (final pat in _symbolPatterns) {
          final m = pat.firstMatch(lines[i]);
          if (m != null) {
            name = m.group(1);
            break;
          }
        }
        if (name == null) continue;
        defs.add((i, name));
        if (defLocation.length < maxNames && !defLocation.containsKey(name)) {
          defLocation[name] = '${p.relative(f, from: workspaceRoot)}:${i + 1}';
        }
      }
      fileDefs[f] = defs;
    }

    final identRe = RegExp(r'[_a-zA-Z$][\w$]*');
    final calleesOf = <String, Set<String>>{};
    final callersOf = <String, Set<String>>{};
    var edgeCount = 0;
    for (final f in files) {
      final lines = fileLines[f];
      final defs = fileDefs[f];
      if (lines == null || defs == null || defs.isEmpty) continue;
      for (var d = 0; d < defs.length; d++) {
        final (lineIdx, callerName) = defs[d];
        var end = d + 1 < defs.length ? defs[d + 1].$1 : lineIdx + maxRegionLines;
        if (end > lines.length) end = lines.length;
        if (end - lineIdx > maxRegionLines) end = lineIdx + maxRegionLines;
        final callees = <String>{};
        for (var i = lineIdx; i < end && callees.length < maxCalleesPerCaller; i++) {
          for (final m in identRe.allMatches(lines[i])) {
            final tok = m.group(0)!;
            if (tok == callerName) continue;
            if (defLocation.containsKey(tok)) callees.add(tok);
            if (callees.length >= maxCalleesPerCaller) break;
          }
        }
        if (callees.isEmpty) continue;
        calleesOf.putIfAbsent(callerName, () => <String>{}).addAll(callees);
        for (final c in callees) {
          if (edgeCount >= maxEdgesOut) break;
          callersOf.putIfAbsent(c, () => <String>{}).add(callerName);
          edgeCount++;
        }
      }
    }

    final buffer = StringBuffer();
    if (symbol.isEmpty) {
      buffer.writeln(
          'call_graph: $edgeCount edge (dari ${defLocation.length} definisi/${files.length} file)');
      var shown = 0;
      final names = calleesOf.keys.toList()..sort();
      for (final name in names) {
        if (shown >= limit) break;
        final callees = calleesOf[name]!.toList()..sort();
        buffer.writeln('$name (${defLocation[name] ?? '?'}) -> ${callees.join(', ')}');
        shown++;
      }
      if (shown == 0) buffer.writeln('(tidak ada call edge ditemukan)');
      return ToolResult(callId: '', content: buffer.toString().trim());
    }

    final callees = (calleesOf[symbol] ?? const <String>{}).toList()..sort();
    final callers = (callersOf[symbol] ?? const <String>{}).toList()..sort();
    if (callees.isEmpty && callers.isEmpty) {
      return ToolResult(
        callId: '',
        content: 'tidak ada call edge untuk "$symbol"',
      );
    }
    buffer.writeln('call_graph: $symbol (${defLocation[symbol] ?? '?'})');
    buffer.writeln('callees (${callees.length}):');
    for (final c in callees.take(limit)) {
      buffer.writeln('  $symbol -> $c');
    }
    buffer.writeln('callers (${callers.length}):');
    for (final c in callers.take(limit)) {
      buffer.writeln('  $c -> $symbol');
    }
    return ToolResult(callId: '', content: buffer.toString().trim());
  }

  List<String> _collectFiles(String startPath) {
    final out = <String>[];
    void walk(String dirPath) {
      if (out.length >= maxFiles) return;
      final dir = Directory(dirPath);
      List<FileSystemEntity> entries;
      try {
        entries = dir.listSync(followLinks: false);
      } on FileSystemException {
        return;
      }
      entries.sort((a, b) => a.path.compareTo(b.path));
      for (final e in entries) {
        if (out.length >= maxFiles) return;
        final leaf = p.basename(e.path);
        if (e is Link) continue;
        if (e is Directory) {
          if (_junkDirs.contains(leaf)) continue;
          walk(e.path);
        } else if (e is File &&
            _codeExts.contains(p.extension(leaf)) &&
            e.lengthSync() <= maxFileSize) {
          out.add(e.path);
        }
      }
    }

    walk(startPath);
    return out;
  }

  List<String> _symbolsOf(String filePath) {
    final out = <String>[];
    try {
      final lines = File(filePath).readAsLinesSync();
      final relPath = p.relative(filePath, from: workspaceRoot);
      for (var i = 0; i < lines.length; i++) {
        for (final pat in _symbolPatterns) {
          final m = pat.firstMatch(lines[i]);
          if (m != null) {
            out.add('$relPath:${i + 1}: ${_trim(lines[i], 160)}');
            break;
          }
        }
      }
    } on FileSystemException {
      return const [];
    }
    return out;
  }

  bool _isDefinition(String line, String symbol) {
    for (final pat in _symbolPatterns) {
      final m = pat.firstMatch(line);
      if (m != null && m.group(1) == symbol) return true;
    }
    return false;
  }

  static String _trim(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';
}
