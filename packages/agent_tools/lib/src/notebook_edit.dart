import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

import 'file_safety.dart';
import 'path_safety.dart';

/// Normalisasi `source` nbformat: string atau list of string menjadi
/// list of baris (setiap baris diakhiri '\n' kecuali baris terakhir).
List<String> _nbSourceLines(dynamic source) {
  if (source is List) {
    return [for (final l in source) l.toString()];
  }
  final text = source?.toString() ?? '';
  if (text.isEmpty) return const <String>[];
  final lines = text.split('\n');
  return [
    for (var i = 0; i < lines.length; i++)
      i == lines.length - 1 ? lines[i] : '${lines[i]}\n',
  ];
}

String _nbSourceText(List<String> lines) => lines.join();

Map<String, dynamic> _newCell(String cellType, List<String> source) => {
  'cell_type': cellType,
  if (cellType == 'code') 'execution_count': null,
  'metadata': <String, dynamic>{},
  if (cellType == 'code') 'outputs': <dynamic>[],
  'source': source,
};

/// notebook_edit — edit file Jupyter Notebook (.ipynb) di workspace
/// (GUI-TOOLS-P1). Struktural murni: baca ringkasan/cell, sisip, perbarui,
/// dan hapus cell mengikuti nbformat 4 (cell markdown/code). Eksekusi
/// kernel tidak termasuk — gunakan `execute_code` untuk menjalankan kode.
/// File yang sudah ada dibackup ke `.bak` (pola write_file); penulisan
/// dijail ke workspace via [PathSafety] + [writeDenial].
class NotebookEditTool implements Tool {
  const NotebookEditTool({this.workspaceRoot = '.'});

  final String workspaceRoot;

  static const _maxNotebookBytes = 8 * 1024 * 1024;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'notebook_edit',
    description:
        'Edit notebook Jupyter (.ipynb) di workspace. action: read '
        '(ringkasan cell atau satu cell via cell_index), insert '
        '(cell_type markdown|code + source, opsional index), update '
        '(index + source, opsional clear_outputs), delete (index). '
        'File dibackup ke .bak sebelum ditulis.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['read', 'insert', 'update', 'delete'],
        },
        'path': {
          'type': 'string',
          'description': 'Path file .ipynb relatif workspace.',
        },
        'cell_index': {
          'type': 'integer',
          'description': 'Indeks cell 0-based (read/update/delete).',
        },
        'cell_type': {
          'type': 'string',
          'enum': ['markdown', 'code'],
          'description': 'Tipe cell untuk insert (default markdown).',
        },
        'source': {
          'type': 'string',
          'description': 'Isi cell untuk insert/update.',
        },
        'clear_outputs': {
          'type': 'boolean',
          'description':
              'Update: kosongkan outputs + execution_count cell code '
              '(default false).',
        },
      },
      'required': ['action', 'path'],
    },
    risk: 'medium',
  );

  /// Notebook kosong nbformat 4 untuk insert pada file baru.
  Map<String, dynamic> _emptyNotebook() => {
    'cells': <dynamic>[],
    'metadata': <String, dynamic>{},
    'nbformat': 4,
    'nbformat_minor': 5,
  };

  Map<String, dynamic> _loadOrNew(String resolved, String rel,
      {required bool create}) {
    final file = File(resolved);
    if (!file.existsSync()) {
      if (create) return _emptyNotebook();
      throw StateError('file tidak ditemukan: $rel');
    }
    if (file.lengthSync() > _maxNotebookBytes) {
      throw StateError('notebook melebihi batas 8 MiB');
    }
    final doc = jsonDecode(file.readAsStringSync());
    if (doc is! Map<String, dynamic>) {
      throw StateError('bukan notebook JSON valid: $rel');
    }
    final cells = doc['cells'];
    if (cells is! List) {
      throw StateError('notebook tanpa daftar cells: $rel');
    }
    return doc;
  }

  List<Map<String, dynamic>> _cells(Map<String, dynamic> doc) =>
      (doc['cells'] as List).cast<Map<String, dynamic>>();

  void _validateCellType(String cellType) {
    if (cellType != 'markdown' && cellType != 'code') {
      throw ArgumentError("cell_type harus 'markdown' atau 'code'");
    }
  }

  String _cellSummary(int index, Map<String, dynamic> cell) {
    final source = _nbSourceText(_nbSourceLines(cell['source']));
    final first = source.isEmpty
        ? ''
        : source.split('\n').firstWhere((l) => l.trim().isNotEmpty,
            orElse: () => '');
    final outs = cell['outputs'];
    final nOuts = cell['cell_type'] == 'code' && outs is List ? outs.length : 0;
    return '$index\t${cell['cell_type']}\t${source.split('\n').length} lines'
        '${nOuts > 0 ? '\toutputs=$nOuts' : ''}\t$first';
  }

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = (args['action'] as String?)?.trim() ?? '';
    final rel = (args['path'] as String?)?.trim() ?? '';
    try {
      if (action.isEmpty) {
        return const ToolResult(
            callId: '', content: 'action wajib diisi', isError: true);
      }
      if (rel.isEmpty) {
        return const ToolResult(
            callId: '', content: 'path wajib diisi', isError: true);
      }
      final resolved = PathSafety.resolveInRoot(workspaceRoot, rel);
      if (resolved == null) {
        return const ToolResult(
            callId: '', content: 'Path di luar workspace', isError: true);
      }
      final doc = _loadOrNew(resolved, rel, create: action == 'insert');
      final cells = _cells(doc);

      switch (action) {
        case 'read':
          final idx = (args['cell_index'] ?? args['index']) as num?;
          if (idx != null) {
            final i = idx.toInt();
            if (i < 0 || i >= cells.length) {
              throw RangeError.range(i, 0, cells.length - 1, 'cell_index');
            }
            final cell = cells[i];
            return ToolResult(
              callId: '',
              content: const JsonEncoder.withIndent('  ')
                  .convert(_cellDetail(i, cell)),
            );
          }
          final buf = StringBuffer(
            'nbformat ${doc['nbformat'] ?? '?'}, ${cells.length} cell:\n',
          );
          for (var i = 0; i < cells.length; i++) {
            buf.writeln(_cellSummary(i, cells[i]));
          }
          return ToolResult(callId: '', content: buf.toString().trimRight());

        case 'insert':
          final cellType = ((args['cell_type'] as String?) ?? 'markdown')
              .trim();
          _validateCellType(cellType);
          final source = (args['source'] as String?) ?? '';
          final idx = args['index'] as num?;
          var at = cells.length;
          if (idx != null) {
            at = idx.toInt();
            if (at < 0 || at > cells.length) {
              throw RangeError.range(at, 0, cells.length, 'index');
            }
          }
          cells.insert(at, _newCell(cellType, _nbSourceLines(source)));
          await _save(resolved, rel, doc);
          return ToolResult(
              callId: '', content: 'OK insert cell $at ($cellType) → $rel');

        case 'update':
          final idx = (args['cell_index'] ?? args['index']) as num?;
          if (idx == null) {
            return const ToolResult(
                callId: '', content: 'cell_index wajib untuk update',
                isError: true);
          }
          final i = idx.toInt();
          if (i < 0 || i >= cells.length) {
            throw RangeError.range(i, 0, cells.length - 1, 'cell_index');
          }
          final source = args['source'];
          if (source != null) {
            cells[i]['source'] = _nbSourceLines(source);
          }
          if (args['clear_outputs'] == true && cells[i]['cell_type'] == 'code') {
            cells[i]['outputs'] = <dynamic>[];
            cells[i]['execution_count'] = null;
          }
          await _save(resolved, rel, doc);
          return ToolResult(callId: '', content: 'OK update cell $i → $rel');

        case 'delete':
          final idx = (args['cell_index'] ?? args['index']) as num?;
          if (idx == null) {
            return const ToolResult(
                callId: '', content: 'cell_index wajib untuk delete',
                isError: true);
          }
          final i = idx.toInt();
          if (i < 0 || i >= cells.length) {
            throw RangeError.range(i, 0, cells.length - 1, 'cell_index');
          }
          cells.removeAt(i);
          await _save(resolved, rel, doc);
          return ToolResult(callId: '', content: 'OK delete cell $i → $rel');

        default:
          return ToolResult(
            callId: '',
            content: "action tidak dikenal: $action (read|insert|update|delete)",
            isError: true,
          );
      }
    } on RangeError catch (e) {
      return ToolResult(callId: '', content: e.message?.toString() ?? '$e',
          isError: true);
    } on ArgumentError catch (e) {
      return ToolResult(callId: '', content: '${e.message ?? e}', isError: true);
    } on StateError catch (e) {
      return ToolResult(callId: '', content: e.message, isError: true);
    } on FormatException catch (e) {
      return ToolResult(
          callId: '', content: 'notebook JSON tidak valid: ${e.message}',
          isError: true);
    }
  }

  Map<String, dynamic> _cellDetail(int index, Map<String, dynamic> cell) => {
    'index': index,
    'cell_type': cell['cell_type'],
    'source': _nbSourceText(_nbSourceLines(cell['source'])),
    if (cell['cell_type'] == 'code')
      'outputs': [
        for (final o in (cell['outputs'] as List? ?? const []))
          o is Map<String, dynamic>
              ? {
                  'output_type': o['output_type'],
                  'text': o['text'] is List
                      ? _nbSourceText(_nbSourceLines(o['text']))
                      : o['text']?.toString(),
                }
              : o.toString(),
      ],
    if (cell['cell_type'] == 'code') 'execution_count': cell['execution_count'],
  };

  Future<void> _save(String resolved, String rel, Map<String, dynamic> doc) async {
    final denial = writeDenial(rel);
    if (denial != null) {
      throw StateError(denial);
    }
    final backupPath = PathSafety.resolveInRoot(workspaceRoot, '$rel.bak');
    if (backupPath == null) {
      throw StateError('Path backup tidak aman; operasi dibatalkan.');
    }
    final file = File(resolved);
    if (await file.exists()) {
      await file.copy(backupPath);
    }
    await file.parent.create(recursive: true);
    final rechecked = PathSafety.resolveInRoot(workspaceRoot, rel);
    if (rechecked == null || rechecked != file.absolute.path) {
      throw StateError('Path berubah saat penulisan; operasi dibatalkan.');
    }
    await file.writeAsString(const JsonEncoder.withIndent(' ').convert(doc));
  }
}
