import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Session session;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('dbq_');
    session = Session(id: 's', channel: 'cli', userKey: 'u');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  ToolContext ctx() => ToolContext(session: session, workspacePath: tmp.path);

  DbQueryTool tool({
    DbQueryCommandRunner? runner,
    Map<String, String> env = const {},
  }) =>
      DbQueryTool(
        workspaceRoot: tmp.path,
        secretSource: () => env,
        commandRunner:
            runner ?? ((exe, argv, e) async => ProcessResult(0, 0, '', '')),
      );

  test('DML/DDL dan multi-statement ditolak (fail-closed)', () async {
    final r1 = await tool().run({
      'driver': 'psql',
      'sql': 'DROP TABLE users',
      'database': 'env:PGDSN',
    }, ctx());
    expect(r1.isError, isTrue);
    expect(r1.content, contains('read-only'));

    final r2 = await tool().run({
      'driver': 'sqlite3',
      'sql': 'SELECT 1; SELECT 2',
      'database': 'data.db',
    }, ctx());
    expect(r2.isError, isTrue);
    expect(r2.content, contains('tanpa titik koma'));
  });

  test('psql tanpa env:VAR DSN ditolak', () async {
    final r = await tool().run({
      'driver': 'psql',
      'sql': 'SELECT 1',
      'database': 'postgresql://u:pass@localhost/db',
    }, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('env:VAR'));
  });

  test('env hilang -> fail-closed', () async {
    final r = await tool().run({
      'driver': 'psql',
      'sql': 'SELECT 1',
      'database': 'env:PGDSN_MISSING',
    }, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('fail-closed'));
  });

  test('psql membungkus BEGIN READ ONLY + redact nilai secret', () async {
    String? captured;
    final r = await tool(
      env: const {'PGDSN': 'postgresql://u:hunter2@localhost/db'},
      runner: (exe, argv, e) async {
        captured = argv.join('\u0000');
        return ProcessResult(0, 0, 'id,name\n1,a', '');
      },
    ).run({
      'driver': 'psql',
      'sql': 'SELECT * FROM t',
      'database': 'env:PGDSN',
    }, ctx());
    expect(r.isError, isFalse);
    expect(captured, contains('BEGIN READ ONLY'));
    expect(captured, contains('ROLLBACK'));
    expect(r.content, contains('id,name'));
  });

  test('sqlite3 path di luar workspace ditolak; mode=ro dipakai', () async {
    final r1 = await tool().run({
      'driver': 'sqlite3',
      'sql': 'SELECT 1',
      'database': '../outside.db',
    }, ctx());
    expect(r1.isError, isTrue);
    expect(r1.content, contains('di luar workspace'));

    String? argv0;
    final db = File('${tmp.path}/data/x.db');
    Directory('${tmp.path}/data').createSync();
    db.writeAsStringSync('');
    final r2 = await tool(
      runner: (exe, argv, e) async {
        argv0 = argv.join('\u0000');
        return ProcessResult(0, 0, '1', '');
      },
    ).run({
      'driver': 'sqlite3',
      'sql': 'SELECT 1',
      'database': 'data/x.db',
    }, ctx());
    expect(r2.isError, isFalse);
    expect(argv0, contains('mode=ro'));
  });

  test('mysql wajib password_env; MYSQL_PWD diinjeksi via environment', () async {
    final r1 = await tool().run({
      'driver': 'mysql',
      'sql': 'SELECT 1',
      'database': 'shop',
    }, ctx());
    expect(r1.isError, isTrue);
    expect(r1.content, contains('password_env'));

    Map<String, String>? envUsed;
    final r2 = await tool(
      env: const {'MYSQL_PWD': 's3cret'},
      runner: (exe, argv, e) async {
        envUsed = e;
        return ProcessResult(0, 0, 'ok', '');
      },
    ).run({
      'driver': 'mysql',
      'sql': 'SELECT 1',
      'database': 'shop',
      'password_env': 'env:MYSQL_PWD',
    }, ctx());
    expect(r2.isError, isFalse);
    expect(envUsed, containsPair('MYSQL_PWD', 's3cret'));
  });

  test('ProcessException -> pesan binary tidak ditemukan', () async {
    final r = await tool(
      env: const {'PGDSN': 'postgresql://u:p@localhost/db'},
      runner: (exe, argv, e) async => throw const ProcessException(
        'psql',
        <String>[],
      ),
    ).run({
      'driver': 'psql',
      'sql': 'SELECT 1',
      'database': 'env:PGDSN',
    }, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('tidak ditemukan'));
  });
}
