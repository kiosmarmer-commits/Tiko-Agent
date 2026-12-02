import 'dart:convert';

import 'package:agent_core/agent_core.dart';

/// `sql_guard` — validasi statis SQL sebelum dieksekusi (audit gap #7,
/// pendamping NL-to-SQL: LLM boleh *menyusun* SQL, tapi validator ini yang
/// memutuskan apakah SQL aman dijalankan). Read-only murni, tanpa koneksi
/// database.
///
/// Aturan (fail-closed):
/// - Tepat satu statement; diakhiri opsional satu `;`.
/// - Harus diawali `SELECT` atau `WITH` (CTE read-only).
/// - Kata kunci/fitur berisiko ditolak: DML/DDL (`insert`, `update`,
///   `delete`, `drop`, `alter`, `create`, `truncate`, `replace`),
///   `grant|revoke`, `attach|detach`, `pragma`, `vacuum`, `analyze`,
///   `into` (SELECT ... INTO), dan `;` ganda (statement kedua).
/// - Komentar blok `/* */` ditolak (tempat sembunyikan payload).
/// - Opsi `require_limit`: bila true, query tanpa `LIMIT` ditolak.
class SqlGuardTool implements Tool {
  const SqlGuardTool();

  static final RegExp _commentBlock = RegExp(r'/\*.*?\*/', dotAll: true);
  static final Set<String> _forbiddenKeywords = {
    'insert', 'update', 'delete', 'drop', 'alter', 'create', 'truncate',
    'replace', 'grant', 'revoke', 'attach', 'detach', 'pragma', 'vacuum',
    'analyze', 'reindex',
  };

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'sql_guard',
    description: 'Validasi statis SQL read-only sebelum dieksekusi: satu '
        'statement SELECT/WITH, tanpa DML/DDL/pragma/attach, tanpa komentar '
        'blok. Argumen: sql, require_limit (opsional). Tidak menjalankan '
        'query — hanya memutuskan aman/tidak.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'sql': {'type': 'string', 'description': 'Statement SQL untuk divalidasi.'},
        'require_limit': {
          'type': 'boolean',
          'description': 'Wajib memuat LIMIT (default false).',
        },
      },
      'required': ['sql'],
    },
    risk: 'low',
  );

  /// Validasi murni — dipisah agar bisa dipakai library lain/test.
  static SqlGuardVerdict validate(String sql, {bool requireLimit = false}) {
    final trimmed = sql.trim();
    if (trimmed.isEmpty) {
      return const SqlGuardVerdict(ok: false, reason: 'sql kosong');
    }
    if (_commentBlock.hasMatch(trimmed)) {
      return const SqlGuardVerdict(ok: false, reason: 'komentar blok /* */ ditolak');
    }
    final noLineComments = trimmed.split('\n').map((line) {
      final idx = _lineCommentIndex(line);
      return idx >= 0 ? line.substring(0, idx) : line;
    }).join(' ');

    final body = noLineComments.trim();
    if (body.endsWith(';')) {
      final inner = body.substring(0, body.length - 1);
      if (inner.contains(';')) {
        return const SqlGuardVerdict(ok: false, reason: 'tepat satu statement diizinkan');
      }
    } else if (body.contains(';')) {
      return const SqlGuardVerdict(ok: false, reason: 'tepat satu statement diizinkan');
    }

    // Tokenisasi agresif: karakter non-word dipakai sebagai pemisah.
    // Bias fail-closed — keyword terlarang di dalam string literal pun
    // ikut tertangkap, bukan lolos.
    final tokens = body
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9_]+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) {
      return const SqlGuardVerdict(ok: false, reason: 'sql kosong');
    }
    final first = tokens.first;
    if (first != 'select' && first != 'with') {
      return SqlGuardVerdict(
        ok: false,
        reason: "hanya SELECT/WITH yang diizinkan (ditemukan: '$first')",
      );
    }
    for (final token in tokens) {
      if (_forbiddenKeywords.contains(token)) {
        return SqlGuardVerdict(ok: false, reason: "keyword ditolak: '$token'");
      }
    }
    if (tokens.contains('into')) {
      return const SqlGuardVerdict(ok: false, reason: "SELECT ... INTO ditolak");
    }
    if (requireLimit && !tokens.contains('limit')) {
      return const SqlGuardVerdict(ok: false, reason: "LIMIT wajib (require_limit)");
    }
    return SqlGuardVerdict(
      ok: true,
      reason: 'aman (read-only, satu statement)',
      statement: body,
    );
  }

  static int _lineCommentIndex(String line) {
    var inString = false;
    for (var i = 0; i < line.length - 1; i++) {
      final c = line[i];
      if (c == "'") inString = !inString;
      if (!inString && c == '-' && line[i + 1] == '-') return i;
    }
    return -1;
  }

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final sql = (args['sql'] as String?) ?? '';
    if (sql.trim().isEmpty) {
      return const ToolResult(callId: '', content: 'sql wajib diisi', isError: true);
    }
    final requireLimit = args['require_limit'] == true;
    final verdict = validate(sql, requireLimit: requireLimit);
    return ToolResult(
      callId: '',
      content: jsonEncode({
        'ok': verdict.ok,
        'reason': verdict.reason,
        if (verdict.statement != null) 'statement': verdict.statement,
      }),
      isError: !verdict.ok,
    );
  }
}

/// Hasil validasi [SqlGuardTool.validate].
class SqlGuardVerdict {
  const SqlGuardVerdict({required this.ok, required this.reason, this.statement});

  final bool ok;
  final String reason;
  final String? statement;
}
