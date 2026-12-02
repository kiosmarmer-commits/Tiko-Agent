// R7-lanjutan (docs/22 §3) — nl_to_sql: natural language → SQL SELECT
// read-only via LLM, opt-in (`agent.nl_to_sql`, default false). Tanpa
// generator LLM ter-inject tool menolak fail-closed. Eksekusi memakai
// DbSearchTool (composition): allowlist path, OpenMode.readOnly, satu
// pernyataan SELECT/WITH, denylist, cap baris/sel — tidak ada jalur tulis.
// SQL hasil LLM diverifikasi ulang dengan SqlGuardTool (defense in depth)
// sebelum dieksekusi; `execute` default false (hanya hasilkan SQL).

import 'dart:convert';

import 'package:agent_core/agent_core.dart';

import 'db_search_tool.dart';
import 'sql_guard.dart';

/// `nl_to_sql` — terjemahkan pertanyaan bahasa natural menjadi SATU
/// pernyataan SELECT/WITH SQLite (read-only) memakai generator LLM yang
/// di-inject runtime, lalu opsional eksekusi via `db_search`.
class NlToSqlTool implements Tool {
  NlToSqlTool({
    required List<String> allowedPaths,
    Future<String?> Function(String prompt)? generateSql,
  })  : _db = DbSearchTool(allowedPaths: allowedPaths),
        _generateSql = generateSql;

  final DbSearchTool _db;
  final Future<String?> Function(String prompt)? _generateSql;

  static const _maxQuestionChars = 2000;
  static const _maxSqlChars = 4000;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'nl_to_sql',
        description:
            'Terjemahkan pertanyaan bahasa natural menjadi satu pernyataan '
            'SELECT/WITH SQLite read-only (skema diambil otomatis dari '
            'database yang diizinkan agent.db_search_paths). Default hanya '
            'menghasilkan SQL; set execute=true untuk menjalankannya '
            '(read-only, maks 50 baris). Butuh generator LLM terkonfigurasi '
            '(agent.nl_to_sql).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'db_path': {
              'type': 'string',
              'description': 'Path file database SQLite (harus allowlist).',
            },
            'question': {
              'type': 'string',
              'description': 'Pertanyaan bahasa natural (maks 2000 karakter).',
            },
            'execute': {
              'type': 'boolean',
              'description':
                  'Jalankan SQL hasil generator secara read-only (default '
                  'false — hanya hasilkan SQL).',
            },
          },
          'required': ['db_path', 'question'],
        },
        risk: 'medium',
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final generateSql = _generateSql;
    if (generateSql == null) {
      return const ToolResult(
        callId: '',
        content: 'nl_to_sql nonaktif: generator LLM belum dikonfigurasi '
            '(aktifkan agent.nl_to_sql dan pastikan provider auxiliar ada)',
        isError: true,
      );
    }
    final dbPath = (args['db_path'] as String?)?.trim() ?? '';
    final question = (args['question'] as String?)?.trim() ?? '';
    if (dbPath.isEmpty || question.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'db_path dan question wajib diisi',
        isError: true,
      );
    }
    if (question.length > _maxQuestionChars) {
      return const ToolResult(
        callId: '',
        content: 'question terlalu panjang (maks $_maxQuestionChars karakter)',
        isError: true,
      );
    }

    final schema = await _db.run({'db_path': dbPath}, ctx);
    if (schema.isError) {
      return ToolResult(callId: '', content: schema.content, isError: true);
    }

    final prompt = 'Kamu generator SQL SQLite read-only. Dari skema berikut:\n'
        '${schema.content}\n\n'
        'Tulis SATU pernyataan SELECT atau WITH yang menjawab pertanyaan:\n'
        '$question\n\n'
        'Aturan ketat: hanya pernyataan SELECT/WITH; tanpa tulis/DDL; tanpa '
        'PRAGMA/ATTACH; tanpa multi-statement; tambahkan LIMIT (maks 50) '
        'bila hasil bisa besar; keluarkan HANYA pernyataan SQL-nya — tanpa '
        'penjelasan, tanpa markdown, tanpa titik-koma ganda.';

    String? raw;
    try {
      raw = await generateSql(prompt).timeout(const Duration(seconds: 30));
    } catch (e) {
      return ToolResult(
        callId: '',
        content: 'generator LLM gagal: $e',
        isError: true,
      );
    }
    final sql = _extractSql(raw ?? '');
    if (sql.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'generator tidak menghasilkan SQL yang bisa diekstrak',
        isError: true,
      );
    }
    if (sql.length > _maxSqlChars) {
      return const ToolResult(
        callId: '',
        content: 'SQL hasil generator terlalu panjang (maks $_maxSqlChars)',
        isError: true,
      );
    }

    final verdict = SqlGuardTool.validate(sql);
    if (!verdict.ok) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'error': 'SQL hasil generator ditolak sql_guard',
          'reason': verdict.reason,
          'sql': sql,
        }),
        isError: true,
      );
    }

    final execute = args['execute'] == true;
    if (!execute) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'sql': sql,
          'executed': false,
          'note': 'Belum dieksekusi — set execute=true untuk menjalankan '
              'read-only via db_search.',
        }),
      );
    }

    final executed = await _db.run({'db_path': dbPath, 'query': sql}, ctx);
    if (executed.isError) {
      return ToolResult(callId: '', content: executed.content, isError: true);
    }
    return ToolResult(
      callId: '',
      content: jsonEncode({
        'sql': sql,
        'executed': true,
        'result': jsonDecode(executed.content),
      }),
    );
  }

  /// Ekstrak SQL dari balasan LLM: buang markdown fence, komentar, dan
  /// spasi; ambil baris pernyataan pertama yang berakhir sebelum baris
  /// kosong berikutnya (generator diperintahkan satu pernyataan saja).
  static String _extractSql(String raw) {
    var s = raw.trim();
    final fence = RegExp(
      r'^```[a-zA-Z]*\s*([\s\S]*?)\s*```$',
    ).firstMatch(s);
    if (fence != null) {
      s = fence.group(1)!.trim();
    }
    final lines = s
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('--'))
        .toList();
    if (lines.isEmpty) return '';
    final kept = <String>[];
    for (final line in lines) {
      kept.add(line);
      if (line.contains(';')) break;
    }
    var sql = kept.join(' ').trim();
    while (sql.endsWith(';')) {
      sql = sql.substring(0, sql.length - 1).trim();
    }
    return sql;
  }
}
