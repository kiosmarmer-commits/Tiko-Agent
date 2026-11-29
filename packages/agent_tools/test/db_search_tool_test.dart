import 'dart:convert';
import 'dart:io';
import 'dart:ffi';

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
  late String dbPath;
  late DbSearchTool tool;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('db_search_test_');
    dbPath = '${tmp.path}/test.db';
    final db = sqlite3.open(dbPath);
    db.execute('CREATE TABLE orders (id INTEGER PRIMARY KEY, item TEXT, qty INTEGER)');
    db.execute("INSERT INTO orders (item, qty) VALUES ('kopi', 3)");
    db.execute("INSERT INTO orders (item, qty) VALUES ('teh', 5)");
    db.execute("INSERT INTO orders (item, qty) VALUES ('gula', 2)");
    db.dispose();
    tool = DbSearchTool(allowedPaths: [tmp.path]);
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  ToolContext _ctx() => ToolContext(
        session: Session(id: 's', channel: 'cli', userKey: 'u'),
        workspacePath: tmp.path,
      );

  test('allowlist kosong menolak semua path', () async {
    final empty = DbSearchTool(allowedPaths: []);
    final r = await empty.run({'db_path': dbPath}, _ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('allowlist'));
  });

  test('path luar allowlist ditolak', () async {
    final r = await tool.run({'db_path': '/etc/passwd'}, _ctx());
    expect(r.isError, isTrue);
  });

  test('introspeksi skema tanpa query', () async {
    final r = await tool.run({'db_path': dbPath}, _ctx());
    expect(r.isError, isFalse);
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    final tables = (out['tables'] as List).cast<Map<String, dynamic>>();
    expect(tables.single['table'], 'orders');
    expect((tables.single['columns'] as List), contains('item:TEXT'));
  });

  test('SELECT sederhana mengembalikan baris', () async {
    final r = await tool.run(
      {'db_path': dbPath, 'query': 'SELECT item, qty FROM orders ORDER BY qty DESC'},
      _ctx(),
    );
    expect(r.isError, isFalse);
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    expect(out['rows_returned'], 3);
    expect((out['results'] as List).first['item'], 'teh');
  });

  test('query tulisan ditolak walau file read-only gagal menolak parser',
      () async {
    final r = await tool.run(
      {'db_path': dbPath, 'query': "DELETE FROM orders WHERE id = 1"},
      _ctx(),
    );
    expect(r.isError, isTrue);
    expect(r.content, contains('delete'));
  });

  test('INSERT lewat WITH/CTE-like juga ditolak', () async {
    final r = await tool.run(
      {'db_path': dbPath, 'query': "WITH x AS (SELECT 1) INSERT INTO orders VALUES (9, 'x', 1)"},
      _ctx(),
    );
    expect(r.isError, isTrue);
  });

  test('PRAGMA dan ATTACH ditolak', () async {
    final r1 = await tool.run(
      {'db_path': dbPath, 'query': 'PRAGMA table_info(orders)'},
      _ctx(),
    );
    expect(r1.isError, isTrue);
    final r2 = await tool.run(
      {'db_path': dbPath, 'query': "ATTACH DATABASE 'x.db' AS x"},
      _ctx(),
    );
    expect(r2.isError, isTrue);
  });

  test('multi-statement ditolak', () async {
    final r = await tool.run(
      {'db_path': dbPath, 'query': 'SELECT 1; SELECT 2'},
      _ctx(),
    );
    expect(r.isError, isTrue);
  });

  test('tabel data berisi kata terlarang dalam nilai string tetap lolos',
      () async {
    final db = sqlite3.open(dbPath);
    db.execute("INSERT INTO orders (item, qty) VALUES ('create event log', 1)");
    db.dispose();
    final r = await tool.run(
      {'db_path': dbPath, 'query': "SELECT item FROM orders WHERE item LIKE '%event%'"},
      _ctx(),
    );
    expect(r.isError, isFalse);
    expect(r.content, contains('create event log'));
  });

  test('file db korup/bukan sqlite gagal jujur', () async {
    final badPath = '${tmp.path}/bad.db';
    File(badPath).writeAsStringSync('bukan database');
    final r = await tool.run({'db_path': badPath}, _ctx());
    expect(r.isError, isTrue);
  });
}
