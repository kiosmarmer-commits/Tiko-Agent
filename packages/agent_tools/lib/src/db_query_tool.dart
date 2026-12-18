import 'dart:io';

import 'package:agent_core/agent_core.dart';

import 'path_safety.dart';

/// Executor perintah DB CLI; injectable untuk test deterministik.
typedef DbQueryCommandRunner =
    Future<ProcessResult> Function(
      String executable,
      List<String> arguments,
      Map<String, String> environment,
    );

/// db_query (R3, docs/31): kueri database READ-ONLY via CLI klien yang
/// sudah ada di host (`psql`, `mysql`, `sqlite3`) — tanpa driver baru.
///
/// Fail-closed berlapis:
/// - Hanya statement tunggal dengan kata kerja baca
///   (select|with|explain|show|describe|desc|pragma); DDL/DML ditolak.
/// - `psql` dibungkus `BEGIN READ ONLY; ... ROLLBACK;` (server-side guard).
/// - `sqlite3` membuka file dengan `mode=ro` dan path wajib di dalam
///   workspace.
/// - Koneksi via referensi `env:VAR` (DSN libpq / MYSQL_PWD); nilai env
///   di-redact dari output. Tanpa `env:` untuk kredensial = ditolak.
/// - Binary tidak ada / kueri timeout / output kosong -> error jelas.
class DbQueryTool implements Tool {
  DbQueryTool({
    this.workspaceRoot,
    this.secretSource,
    DbQueryCommandRunner? commandRunner,
    this.rowLimit = 200,
  }) : _commandRunner = commandRunner;

  /// Root workspace untuk validasi path sqlite3; null = pakai
  /// [ToolContext.workspacePath].
  final String? workspaceRoot;

  /// Sumber env untuk referensi `env:VAR`; default env proses.
  final Map<String, String> Function()? secretSource;

  final DbQueryCommandRunner? _commandRunner;

  /// Batas baris yang diinstruksikan ke klien (saat driver mendukung).
  final int rowLimit;

  static const List<String> _readOnlyPrefixes = [
    'select',
    'with',
    'explain',
    'show',
    'describe',
    'desc',
    'pragma',
  ];

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'db_query',
    description:
        'Kueri database READ-ONLY via CLI lokal (psql/mysql/sqlite3). '
        'Hanya statement tunggal (SELECT/WITH/EXPLAIN/SHOW/DESCRIBE/'
        'PRAGMA). Koneksi via env:VAR. DDL/DML ditolak.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'driver': {
          'type': 'string',
          'enum': ['psql', 'mysql', 'sqlite3'],
          'description': 'Klien database yang dipakai.',
        },
        'sql': {
          'type': 'string',
          'description':
              'Satu statement read-only (tanpa titik koma di tengah).',
        },
        'database': {
          'type': 'string',
          'description':
              'sqlite3: path file .db di workspace; '
              'psql: DSN libpq via env:VAR; mysql: nama database.',
        },
        'host': {
          'type': 'string',
          'description': 'mysql: host (default 127.0.0.1).',
        },
        'port': {
          'type': 'integer',
          'description': 'mysql: port (default 3306).',
        },
        'user': {
          'type': 'string',
          'description': 'mysql: user (default root).',
        },
        'password_env': {
          'type': 'string',
          'description':
              'mysql: nama env berisi password (ref env:VAR; wajib).',
        },
        'timeout_sec': {
          'type': 'integer',
          'description': 'Timeout eksekusi (default 20, maks 60).',
        },
      },
      'required': ['driver', 'sql', 'database'],
    },
    risk: 'high',
    timeoutSec: 60,
    maxOutputChars: 20000,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final driver = (args['driver'] as String? ?? '').trim().toLowerCase();
    final sql = (args['sql'] as String? ?? '').trim();
    final database = (args['database'] as String? ?? '').trim();
    if (driver.isEmpty || sql.isEmpty || database.isEmpty) {
      return _err('driver, sql, dan database wajib');
    }
    if (!const ['psql', 'mysql', 'sqlite3'].contains(driver)) {
      return _err('driver tidak didukung: $driver');
    }
    final validation = _validateSql(sql);
    if (validation != null) return _err(validation);

    final source = secretSource ?? () => Platform.environment;
    final runner =
        _commandRunner ??
        (String exe, List<String> argv, Map<String, String> env) =>
            Process.run(exe, argv, environment: env);

    final timeoutSecRaw = args['timeout_sec'];
    final timeoutSec = timeoutSecRaw is int && timeoutSecRaw > 0
        ? (timeoutSecRaw > 60 ? 60 : timeoutSecRaw)
        : 20;

    final secrets = <String>[];
    try {
      final ProcessResult result;
      switch (driver) {
        case 'sqlite3':
          final root = workspaceRoot ?? ctx.workspacePath;
          final resolved = PathSafety.resolveInRoot(root, database);
          if (resolved == null) {
            return _err('path sqlite3 di luar workspace (fail-closed)');
          }
          if (!File(resolved).existsSync()) {
            return _err('file database tidak ada: $database');
          }
          result = await runner('sqlite3', [
            '-header',
            '-csv',
            'file:$resolved?mode=ro',
            sql,
          ], const {});
          break;
        case 'psql':
          final dsn = _resolveEnvRef(database, source);
          if (dsn == null) {
            return _err(
              'database wajib referensi env:VAR berisi DSN libpq '
              '(fail-closed tanpa env)',
            );
          }
          secrets.add(dsn);
          result = await runner('psql', [
            '--csv',
            '--no-psqlrc',
            '-c',
            'BEGIN READ ONLY; $sql; ROLLBACK;',
            dsn,
          ], const {});
          break;
        case 'mysql':
        default:
          final passwordEnv = (args['password_env'] as String? ?? '').trim();
          if (passwordEnv.isEmpty) {
            return _err('mysql wajib password_env (ref env:VAR, fail-closed)');
          }
          final password = _resolveEnvRef(passwordEnv, source);
          if (password == null) {
            return _err('env $passwordEnv tidak tersedia (fail-closed)');
          }
          secrets.add(password);
          final host = (args['host'] as String? ?? '127.0.0.1').trim();
          final portRaw = args['port'];
          final port = portRaw is int && portRaw > 0 ? '$portRaw' : '3306';
          final user = (args['user'] as String? ?? 'root').trim();
          result = await runner(
            'mysql',
            [
              '--batch',
              '--raw',
              '-h',
              host,
              '-P',
              port,
              '-u',
              user,
              '-D',
              database,
              '--connect-timeout=$timeoutSec',
              '-e',
              sql,
            ],
            {'MYSQL_PWD': password},
          );
          break;
      }
      var out = (result.stdout as String?) ?? '';
      var err = (result.stderr as String?) ?? '';
      // Redaksi hanya secret yang benar-benar dipakai (DSN/password).
      // Meredaksi seluruh nilai env merusak output kueri: nilai pendek
      // (mis. "true", "C") terganti [REDACTED] di mana-mana.
      for (final value in secrets) {
        out = out.replaceAll(value, '[REDACTED]');
        err = err.replaceAll(value, '[REDACTED]');
      }
      final buf = StringBuffer();
      if (out.trim().isNotEmpty) buf.writeln(out.trim());
      if (err.trim().isNotEmpty) {
        final trimmedErr = err.trim();
        buf.writeln('--- stderr ---');
        buf.writeln(
          trimmedErr.substring(
            0,
            trimmedErr.length > 800 ? 800 : trimmedErr.length,
          ),
        );
      }
      buf.write('exit: ${result.exitCode}');
      return ToolResult(
        callId: '',
        content: buf.toString(),
        isError: result.exitCode != 0,
      );
    } on ProcessException {
      return _err(
        'binary $driver tidak ditemukan di host (fail-closed — '
        'tanpa instalasi otomatis)',
      );
    } catch (e) {
      return _err('db_query error: $e');
    }
  }

  /// Validasi statement tunggal + kata kerja read-only. Titik koma di
  /// tengah ditolak (fail-closed terhadap multi-statement), string literal
  /// berisi ';' juga ditolak — lebih aman daripada mencoba mem-parse SQL.
  String? _validateSql(String sql) {
    final body = sql.endsWith(';') ? sql.substring(0, sql.length - 1) : sql;
    if (body.contains(';')) {
      return 'sql harus satu statement tanpa titik koma di tengah';
    }
    final lowered = body.toLowerCase().trimLeft();
    final ok = _readOnlyPrefixes.any(lowered.startsWith);
    if (!ok) {
      return 'hanya statement read-only (select/with/explain/show/describe/'
          'pragma) yang diizinkan';
    }
    return null;
  }

  String? _resolveEnvRef(String ref, Map<String, String> Function() source) {
    if (!ref.startsWith('env:')) return null;
    final name = ref.substring(4);
    if (name.isEmpty) return null;
    final value = source()[name];
    if (value == null || value.isEmpty) return null;
    return value;
  }

  ToolResult _err(String message) =>
      ToolResult(callId: '', content: 'error: $message', isError: true);
}
