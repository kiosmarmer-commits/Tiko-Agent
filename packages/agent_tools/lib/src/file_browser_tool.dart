import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;

import 'path_safety.dart';
import 'file_safety.dart';
import 'file_io.dart';

/// File browser tool (plugin Hermes-parity): eksplorasi read-only workspace.
///
/// Actions:
/// - `tree`: daftar direktori ber-depth-limit dengan batas ukuran entri.
/// - `stat`: metadata satu path (ukuran, tipe, mtime).
/// - `preview`: baca potongan file (offset/limit baris) dengan cap byte.
/// - `glob`: cari file pola glob di dalam root.
///
/// Semua path di-resolve lewat [PathSafety.resolveInRoot] — anti-traversal
/// dan anti-symlink-escape; path yang ditolak fail-closed.
class FileBrowserTool implements Tool {
  FileBrowserTool({
    this.maxEntries = 500,
    this.maxPreviewBytes = 64 * 1024,
    this.defaultDepth = 3,
  });

  final int maxEntries;
  final int maxPreviewBytes;
  final int defaultDepth;

  String get name => 'file_browser';

  String get description =>
      'Read-only workspace file browser: directory tree, stat, line-ranged '
      'preview, and glob search. Paths are resolved inside the workspace.';

  @override
  ToolSpec get spec => ToolSpec(
        name: name,
        description: description,
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['tree', 'stat', 'preview', 'glob'],
            },
            'path': {'type': 'string'},
            'depth': {'type': 'integer'},
            'offset': {'type': 'integer'},
            'limit': {'type': 'integer'},
            'pattern': {'type': 'string'},
          },
          'required': ['action'],
        },
        risk: 'low',
      );

  ToolResult _err(String message) => ToolResult(
        callId: '',
        content: jsonEncode({'error': message}),
        isError: true,
      );

  String? _resolve(String workspacePath, String? path) {
    final raw = (path ?? '.').trim();
    final target = raw.isEmpty ? '.' : raw;
    return PathSafety.resolveInRoot(workspacePath, target);
  }

  Future<List<Map<String, dynamic>>> _walk(Directory dir, int depth, int maxDepth) async {
    final out = <Map<String, dynamic>>[];
    if (out.length >= maxEntries) return out;
    final entities = await dir.list(followLinks: false).toList()
      ..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
    for (final e in entities) {
      if (out.length >= maxEntries) break;
      final type = await FileSystemEntity.type(e.path, followLinks: true);
      final entry = <String, dynamic>{
        'name': p.basename(e.path),
        'type': type == FileSystemEntityType.directory
            ? 'dir'
            : type == FileSystemEntityType.file
                ? 'file'
                : 'other',
      };
      if (type == FileSystemEntityType.file) {
        entry['size'] = await File(e.path).length();
      }
      out.add(entry);
      if (type == FileSystemEntityType.directory && depth < maxDepth) {
        out.addAll(await _walk(Directory(e.path), depth + 1, maxDepth));
      }
    }
    return out;
  }

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    try {
      final action = args['action'] as String?;
      final rawPath = (args['path'] as String? ?? '.').trim();
      final resolved = _resolve(ctx.workspacePath, rawPath);
      if (resolved == null) return _err('Path di luar workspace atau tidak valid');
      final policyPath = rawPath == '.' ? '' : rawPath;
      final readBlock = readBlockError(policyPath);
      if (readBlock != null || isRuntimeStatePath(policyPath)) {
        return _err(readBlock ?? 'Read denied: state runtime .tiko/ diblokir');
      }
      switch (action) {
        case 'tree':
          final depth =
              (args['depth'] as int?) ?? defaultDepth;
          if (depth < 1 || depth > 8) return _err('depth harus 1..8');
          final entries = await _walk(Directory(resolved), 0, depth);
          return ToolResult(
            callId: '',
            content: jsonEncode({
              'root': resolved,
              'depth': depth,
              'truncated': entries.length >= maxEntries,
              'entries': entries,
            }),
            isError: false,
          );
        case 'stat':
          final type = await FileSystemEntity.type(resolved, followLinks: true);
          if (type == FileSystemEntityType.notFound) {
            return _err('Path tidak ada: $resolved');
          }
          final stat = await FileStat.stat(resolved);
          return ToolResult(
            callId: '',
            content: jsonEncode({
              'path': resolved,
              'type': type == FileSystemEntityType.directory ? 'dir' : 'file',
              if (type == FileSystemEntityType.file)
                'size': await File(resolved).length(),
              'modified': stat.modified.toIso8601String(),
            }),
            isError: false,
          );
        case 'preview':
          final type = await FileSystemEntity.type(resolved, followLinks: true);
          if (type != FileSystemEntityType.file) {
            return _err('preview hanya untuk file');
          }
          final f = File(resolved);
          final fileLength = await f.length();
          final bytes = await FileTextIO.readBytesPrefix(f, maxPreviewBytes);
          final lines = utf8.decode(bytes, allowMalformed: true).split('\n');
          final offset = ((args['offset'] as int?) ?? 0).clamp(0, lines.length);
          final limit = ((args['limit'] as int?) ?? 100).clamp(1, 1000);
          final slice = lines.skip(offset).take(limit).toList();
          return ToolResult(
            callId: '',
            content: jsonEncode({
              'path': resolved,
              'offset': offset,
              'total_lines': lines.length,
              'truncated_bytes': fileLength > maxPreviewBytes,
              'lines': slice,
            }),
            isError: false,
          );
        case 'glob':
          final pattern = args['pattern'] as String?;
          if (pattern == null || pattern.isEmpty) {
            return _err('pattern is required');
          }
          final results = <String>[];
          await for (final e in Directory(resolved)
              .list(recursive: true, followLinks: false)) {
            if (results.length >= maxEntries) break;
            final rel = p.relative(e.path, from: resolved);
            if (rel.startsWith('..')) continue;
            if (isSensitiveBasename(p.basename(rel)) ||
                isRuntimeStatePath(rel)) {
              continue;
            }
            if (_globMatch(rel, pattern)) results.add(rel);
          }
          return ToolResult(
            callId: '',
            content: jsonEncode({
              'pattern': pattern,
              'matches': results,
            }),
            isError: false,
          );
        default:
          return _err('Unknown action: $action');
      }
    } catch (e) {
      return _err(e.toString());
    }
  }

  /// Match glob sederhana: `*` (bukan `/`), `**` (termasuk `/`), `?`.
  bool _globMatch(String candidate, String pattern) {
    final regex = RegExp('^${RegExp.escape(pattern)
        .replaceAll(r'\*\*', '.*')
        .replaceAll(r'\*', r'[^/]*')
        .replaceAll(r'\?', '.')}\$');
    return regex.hasMatch(candidate);
  }
}
