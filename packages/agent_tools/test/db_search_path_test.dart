import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart' hide Session;
import 'package:test/test.dart';

void main() {
  setUpAll(() {
    open.overrideFor(OperatingSystem.linux, () {
      return DynamicLibrary.open('libsqlite3.so.0');
    });
  });

  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('db_search_path_test_');
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  ToolContext ctx() => ToolContext(
        session: Session(id: 's', channel: 'cli', userKey: 'u'),
        workspacePath: tmp.path,
      );

  test('entri allowlist relatif di-resolve terhadap workspace', () async {
    final dbDir = Directory('${tmp.path}/data/db')
      ..createSync(recursive: true);
    final db = sqlite3.open('${dbDir.path}/app.db');
    db.execute('CREATE TABLE t (x TEXT)');
    db.execute("INSERT INTO t VALUES ('v')");
    db.dispose();

    final tool = DbSearchTool(allowedPaths: ['data/db']);
    final r = await tool.run({'db_path': '${dbDir.path}/app.db'}, ctx());
    expect(r.isError, isFalse, reason: 'allowlist relatif tidak boleh '
        'mati diam-diam hanya karena resolved path selalu absolut');
  });

  test('symlink di dalam allowlist yang menunjuk keluar tetap ditolak',
      () async {
    final allowed = Directory('${tmp.path}/allowed')..createSync();
    final outside = Directory('${tmp.path}/outside')..createSync();
    final outDb = sqlite3.open('${outside.path}/secret.db');
    outDb.execute('CREATE TABLE t (x TEXT)');
    outDb.dispose();
    Link('${allowed.path}/link.db')
        .createSync('${outside.path}/secret.db');

    final tool = DbSearchTool(allowedPaths: [allowed.path]);
    final r = await tool.run({'db_path': '${allowed.path}/link.db'}, ctx());
    expect(r.isError, isTrue, reason: 'normalize saja tidak membongkar '
        'symlink \u2014 target di luar allowlist harus tetap ditolak');
  });

  test("SELECT 'a;b' \u2014 titik-koma dalam literal string diterima", () async {
    final db = sqlite3.open('${tmp.path}/t.db');
    db.execute('CREATE TABLE t (x TEXT)');
    db.execute("INSERT INTO t VALUES ('a;b')");
    db.dispose();

    final tool = DbSearchTool(allowedPaths: [tmp.path]);
    final r = await tool.run({
      'db_path': '${tmp.path}/t.db',
      'query': "SELECT x FROM t WHERE x = 'a;b'",
    }, ctx());
    expect(r.isError, isFalse, reason: 'literal string harus di-strip '
        'SEBELUM cek multi-statement, bukan sesudah');
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    expect(out['rows_returned'], 1);
  });

  test('multi-statement sungguhan tetap ditolak', () async {
    final db = sqlite3.open('${tmp.path}/t.db');
    db.execute('CREATE TABLE t (x TEXT)');
    db.dispose();

    final tool = DbSearchTool(allowedPaths: [tmp.path]);
    final r = await tool.run({
      'db_path': '${tmp.path}/t.db',
      'query': "SELECT x FROM t; DROP TABLE t",
    }, ctx());
    expect(r.isError, isTrue);
  });
}
