import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;

import 'dart_ast_index.dart';
import 'path_safety.dart';

/// F2 (docs/15 §3) — repo map + pencarian simbol tanpa dependensi LSP.
///
/// File **Dart di-index dengan full AST** lewat `package:analyzer`
/// ([DartAstIndex], docs/129): `map`/`find` dari node deklarasi, `refs` dari
/// identifier + situs invoke, dan `graph` dari node invoke aktual — komentar
/// dan string literal tidak menghasilkan simbol/referensi/edge. Invoke di luar
/// fungsi/metode dikategorikan caller `<top-level>`; callee belum di-resolve
/// secara semantik (pencocokan nama ke definisi, bukan resolusi tipe).
///
/// Bahasa lain tetap parser regex per bahasa (def/class Python,
/// function/class JS-TS, dsb.); `find` = definisi, `refs` = word-boundary.
/// Read-only, stateless (pindai ulang tiap panggilan agar selalu segar), guard
/// batas file/ukuran. R6-lite (docs/22 §3) — action `graph`: call-edge graph
/// deterministik; batas callee/edge dijaga agar output bounded.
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
        for (final hit in _symbolHitsOf(f)) {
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
      final relPath = p.relative(f, from: workspaceRoot);
      final index = _dartIndexOf(f);
      if (index != null) {
        // Full AST (Dart): definisi dari node deklarasi, referensi dari
        // identifier + situs invoke (komentar/string tidak ikut).
        final lines = _readLines(f);
        if (action == 'find') {
          for (final sym in index.symbols) {
            if (count >= limit) break;
            if (sym.name != symbol) continue;
            buffer.writeln(
                '$relPath:${sym.startLine}: ${_trim(_lineAt(lines, sym.startLine), 160)}');
            count++;
          }
        } else {
          final lineNumbers =
              (index.references[symbol] ?? const <int>{}).toList()
                ..sort();
          for (final lineNo in lineNumbers) {
            if (count >= limit) break;
            buffer.writeln(
                '$relPath:$lineNo: ${_trim(_lineAt(lines, lineNo), 160)}');
            count++;
          }
        }
        continue;
      }
      final lines = _readLines(f);
      for (var i = 0; i < lines.length && count < limit; i++) {
        final isDef = action == 'find' && _isDefinition(lines[i], symbol);
        final isRef = action == 'refs' && matcher.hasMatch(lines[i]);
        if (isDef || isRef) {
          buffer.writeln('$relPath:${i + 1}: ${_trim(lines[i], 160)}');
          count++;
        }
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

  /// R6-lite — call-edge graph deterministik. File Dart memakai **full AST**
  /// ([DartAstIndex]): edge dari node invoke aktual dengan caller =
  /// fungsi/metode terdalam (`<top-level>` untuk invoke di luar keduanya);
  /// bahasa lain tetap region regex lama ([maxRegionLines]). Edge hanya
  /// dicatat bila callee cocok dengan nama definisi di workspace — belum
  /// resolusi semantik/tipe. Unik per pasangan caller->callee; output bounded
  /// oleh [maxCalleesPerCaller]/[maxEdgesOut]/[limit].
  Future<ToolResult> _graph(List<String> files, String symbol, int limit) async {
    final defLocation = <String, String>{};
    final fileLines = <String, List<String>>{};
    final fileDefs = <String, List<(int, String)>>{};
    final calleesOf = <String, Set<String>>{};
    final callersOf = <String, Set<String>>{};
    var edgeCount = 0;

    void addEdge(String caller, String callee) {
      if (caller == callee || !defLocation.containsKey(callee)) return;
      if (edgeCount >= maxEdgesOut) return;
      final callers = callersOf.putIfAbsent(callee, () => <String>{});
      if (!callers.add(caller)) return; // edge unik per pasangan
      final callees = calleesOf.putIfAbsent(caller, () => <String>{});
      if (callees.length >= maxCalleesPerCaller && !callees.contains(callee)) {
        callers.remove(caller);
        return;
      }
      callees.add(callee);
      edgeCount++;
    }

    // Pass 1 — definisi: full AST untuk Dart, regex untuk bahasa lain.
    for (final f in files) {
      final relPath = p.relative(f, from: workspaceRoot);
      final index = _dartIndexOf(f);
      if (index != null) {
        for (final sym in index.symbols) {
          if (defLocation.length < maxNames &&
              !defLocation.containsKey(sym.name)) {
            defLocation[sym.name] = '$relPath:${sym.startLine}';
          }
        }
        continue;
      }
      final lines = _readLines(f);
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
          defLocation[name] = '$relPath:${i + 1}';
        }
      }
      fileDefs[f] = defs;
    }

    // Pass 2a — edge dari invoke AST (Dart): komentar/string tidak menghasilkan
    // edge, dan invoke top-level diatribusikan ke `<top-level>`.
    for (final f in files) {
      final index = _dartIndexOf(f);
      if (index == null) continue;
      for (final entry in index.invocationsByCaller.entries) {
        for (final callee in entry.value) {
          addEdge(entry.key, callee);
        }
      }
    }

    // Pass 2b — edge region regex (bahasa non-Dart, perilaku lama).
    final identRe = RegExp(r'[_a-zA-Z$][\w$]*');
    for (final f in files) {
      if (_dartIndexOf(f) != null) continue;
      final lines = fileLines[f];
      final defs = fileDefs[f];
      if (lines == null || defs == null || defs.isEmpty) continue;
      for (var d = 0; d < defs.length; d++) {
        final (lineIdx, callerName) = defs[d];
        var end = d + 1 < defs.length ? defs[d + 1].$1 : lineIdx + maxRegionLines;
        if (end > lines.length) end = lines.length;
        if (end - lineIdx > maxRegionLines) end = lineIdx + maxRegionLines;
        for (var i = lineIdx; i < end; i++) {
          for (final m in identRe.allMatches(lines[i])) {
            addEdge(callerName, m.group(0)!);
          }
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

  /// Index full AST untuk file Dart; null untuk bahasa lain, file tak
  /// terbaca, atau parse gagal (pemanggil fallback ke jalur regex).
  DartAstFileIndex? _dartIndexOf(String filePath) {
    if (p.extension(filePath) != '.dart') return null;
    final lines = _readLines(filePath);
    if (lines.isEmpty) return null;
    return DartAstIndex.tryParse(lines.join('\n'));
  }

  List<String> _readLines(String filePath) {
    try {
      return File(filePath).readAsLinesSync();
    } on FileSystemException {
      return const [];
    }
  }

  static String _lineAt(List<String> lines, int oneBased) {
    final i = oneBased - 1;
    return i >= 0 && i < lines.length ? lines[i] : '';
  }

  /// Hits `map` untuk satu file: full AST untuk Dart, regex untuk lainnya.
  List<String> _symbolHitsOf(String filePath) {
    final index = _dartIndexOf(filePath);
    if (index == null) return _symbolsOf(filePath);
    final lines = _readLines(filePath);
    final relPath = p.relative(filePath, from: workspaceRoot);
    return [
      for (final sym in index.symbols)
        '$relPath:${sym.startLine}: '
            '${_trim(_lineAt(lines, sym.startLine), 160)}',
    ];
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
