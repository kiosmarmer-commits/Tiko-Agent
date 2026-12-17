// R7 (docs/22, paper #24-25) — db_search: tool SQL read-only ber-sandbox
// untuk database SQLite. File db hanya dibuka dengan OpenMode.readOnly;
// hanya satu pernyataan SELECT/WITH; ATTACH/DETACH/PRAGMA/multi-statement
// ditolak; baris dan output dibatasi ketat. Allowlist path dari config
// (`agent.db_search_paths`); kosong berarti semua path ditolak.
// Tanpa API key; fail-closed.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart' show ensureSqliteLoader;
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' hide Session;

/// `db_search` — introspeksi skema dan kueri SELECT read-only atas file
/// SQLite yang diizinkan. Kueri ditulis langsung oleh LLM; file dibuka
/// read-only sehingga tulisan apa pun gagal di level engine.
class DbSearchTool implements Tool {
  DbSearchTool({required List<String> allowedPaths})
      : allowedPaths = List.unmodifiable(
          allowedPaths.map((e) => p.normalize(e.trim())).where((e) => e.isNotEmpty),
        );

  /// Absolute/relative path (dinormalisasi) file SQLite yang boleh dibuka.
  /// Di-resolve terhadap workspace saat validasi.
  final List<String> allowedPaths;

  static const _maxRows = 50;
  static const _maxCells = 2000;
  static const _maxTables = 100;
  static const _denyPrefix = ['attach', 'detach', 'pragma'];
  static const _denyWords = [
    'insert', 'update', 'delete', 'create', 'drop', 'alter',
    'replace', 'vacuum', 'reindex', 'begin', 'commit', 'rollback',
  ];

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'db_search',
        description:
            'Introspeksi dan kueri read-only atas database SQLite yang '
            'diizinkan (agent.db_search_paths). Tanpa query: daftar tabel + '
            'kolom. Dengan query: jalankan satu pernyataan SELECT/WITH '
            '(maks 50 baris). Tulisan otomatis gagal — file dibuka '
            'read-only.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'db_path': {
              'type': 'string',
              'description': 'Path file database SQLite (harus allowlist).',
            },
            'query': {
              'type': 'string',
              'description':
                  'Satu pernyataan SELECT/WITH SQLite. Opsional — tanpa ini '
                  'dikembalikan skema.',
            },
          },
          'required': ['db_path'],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    ensureSqliteLoader();
    final dbPathRaw = (args['db_path'] as String?)?.trim() ?? '';
    if (dbPathRaw.isEmpty) {
      return const ToolResult(
        callId: '',
        content: '{"error":"db_path kosong"}',
        isError: true,
      );
    }
    // Path kandidat: relatif di-resolve terhadap workspace, lalu absolut.
    final candidate = p.normalize(p.absolute(
      p.isAbsolute(dbPathRaw) ? dbPathRaw : p.join(ctx.workspacePath, dbPathRaw),
    ));
    // Realpath: symlink di dalam allowlist tidak boleh menembus keluar.
    final resolved = _canonical(candidate);
    // Entri allowlist juga di-absolutkan terhadap workspace (entri relatif
    // seperti `data/db` sebelumnya tidak pernah cocok dengan path absolut).
    final allowed = allowedPaths.any(
      (a) {
        final abs = p.normalize(
          p.isAbsolute(a) ? a : p.join(ctx.workspacePath, a),
        );
        final real = _canonical(abs);
        return real == resolved ||
            resolved.startsWith('$real${p.separator}') ||
            abs == resolved ||
            resolved.startsWith('$abs${p.separator}');
      },
    );
    if (!allowed) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'error':
              'db_path tidak ada di agent.db_search_paths (allowlist kosong '
              'berarti fitur nonaktif). Path ditolak: $resolved',
        }),
        isError: true,
      );
    }
    if (!File(resolved).existsSync()) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'error': 'file tidak ditemukan: $resolved'}),
        isError: true,
      );
    }

    final query = (args['query'] as String?)?.trim() ?? '';
    if (query.isEmpty) {
      return _schema(resolved);
    }
    return _query(resolved, query);
  }

  ToolResult _schema(String resolved) {
    Database? db;
    try {
      db = sqlite3.open(resolved, mode: OpenMode.readOnly);
      final tables = <Map<String, dynamic>>[];
      final rows = db.select(
        "SELECT name FROM sqlite_master WHERE type='table' "
        "AND name NOT LIKE 'sqlite_%' ORDER BY name LIMIT ?",
        [_maxTables],
      );
      for (final row in rows) {
        final name = row['name'] as String;
        final cols = db.select('PRAGMA table_info(${_quoteIdent(name)})');
        tables.add({
          'table': name,
          'columns': [
            for (final c in cols)
              '${c['name']}:${c['type'] ?? ''}',
          ],
        });
      }
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'db': resolved,
          'tables': tables,
          'note': 'Gunakan query SELECT/WITH satu pernyataan, tambahkan '
              'LIMIT bila tabel besar (maks $_maxRows baris per eksekusi).',
        }),
      );
    } catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'error': 'gagal baca db: $e'}),
        isError: true,
      );
    } finally {
      db?.dispose();
    }
  }

  ToolResult _query(String resolved, String query) {
    final check = _validate(query);
    if (check != null) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'error': check}),
        isError: true,
      );
    }
    Database? db;
    try {
      db = sqlite3.open(resolved, mode: OpenMode.readOnly);
      final stmt = db.prepare(query);
      try {
        final rows = <Map<String, dynamic>>[];
        var cells = 0;
        var rowsCapped = false;
        var cellsCapped = false;
        outer:
        for (final row in stmt.select()) {
          if (rows.length >= _maxRows) {
            // Tepat _maxRows baris bukan berarti terpotong — flag hanya
            // bila ada baris ke-_maxRows+1.
            rowsCapped = true;
            break;
          }
          final m = <String, dynamic>{};
          for (final entry in row.entries) {
            if (cells >= _maxCells) {
              // Baris parsial tidak boleh masuk hasil — data setengah
              // kolom menyesatkan pembaca.
              cellsCapped = true;
              break outer;
            }
            final v = entry.value;
            m[entry.key] = v is Uint8List ? '<blob ${v.length}B>' : v;
            cells++;
          }
          rows.add(m);
        }
        return ToolResult(
          callId: '',
          content: jsonEncode({
            'db': resolved,
            'query': query,
            'rows_returned': rows.length,
            'rows_capped': rowsCapped,
            'cells_capped': cellsCapped,
            'results': rows,
          }),
        );
      } finally {
        stmt.dispose();
      }
    } catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'error': 'query gagal: $e'}),
        isError: true,
      );
    } finally {
      db?.dispose();
    }
  }

  /// Fail-closed: hanya satu pernyataan SELECT/WITH; token tulis/DDL,
  /// ATTACH/DETACH/PRAGMA, dan multi-statement ditolak. Literal string dan
  /// komentar dihapus SEBELUM pemeriksaan `;` agar `SELECT 'a;b'` tidak
  /// salah ditolak sebagai multi-statement.
  String? _validate(String query) {
    final single =
        query.endsWith(';') ? query.substring(0, query.length - 1) : query;
    var s = single.toLowerCase();
    s = s.replaceAll(RegExp(r"'([^']|'')*'"), ' ');
    s = s.replaceAll(RegExp(r'--[^\n]*'), ' ');
    s = s.replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), ' ');
    if (s.contains(';')) {
      return 'hanya satu pernyataan — tanda ; tambahan tidak diizinkan';
    }
    final firstWord = RegExp(r'^\s*([a-z]+)').firstMatch(s)?[1] ?? '';
    if (firstWord != 'select' && firstWord != 'with') {
      return "hanya pernyataan SELECT atau WITH — ditemukan '$firstWord'";
    }
    for (final w in [..._denyPrefix, ..._denyWords]) {
      if (RegExp('\\b$w\\b').hasMatch(s)) {
        return "kata kunci non-read-only ditolak: $w";
      }
    }
    return null;
  }

  /// Canonical path: symlink di-resolve bila path ada; path yang belum ada
  /// dikembalikan ternormalisasi (cek eksistensi menyusul).
  static String _canonical(String path) {
    try {
      return File(path).resolveSymbolicLinksSync();
    } catch (_) {
      try {
        return Directory(path).resolveSymbolicLinksSync();
      } catch (_) {
        return p.normalize(p.absolute(path));
      }
    }
  }

  static String _quoteIdent(String name) =>
      '"${name.replaceAll('"', '""')}"';
}
