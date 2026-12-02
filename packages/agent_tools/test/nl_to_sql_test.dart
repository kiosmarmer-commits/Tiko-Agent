import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart' hide Session;
import 'package:test/test.dart';

final _ctx = ToolContext(
  session: Session(id: 'test-session', channel: 'test', userKey: 'test'),
  workspacePath: Directory.systemTemp.path,
);

/// Database SQLite nyata di temp: tabel `kota` 3 baris.
(String path, void Function() dispose) _makeDb() {
  final dir = Directory.systemTemp.createTempSync('nl2sql-test');
  final dbPath = p.join(dir.path, 'test.db');
  final db = sqlite3.open(dbPath);
  db.execute('CREATE TABLE kota (nama TEXT, populasi INTEGER)');
  db.execute(
    "INSERT INTO kota VALUES ('Bandung', 2500000), "
    "('Jakarta', 10000000), ('Surabaya', 2900000)",
  );
  db.dispose();
  return (dbPath, () => dir.deleteSync(recursive: true));
}

void main() {
  setUpAll(() {
    // Sandbox hanya menyediakan libsqlite3.so.0 (pola test db_search).
    open.overrideFor(OperatingSystem.linux, () {
      return DynamicLibrary.open('libsqlite3.so.0');
    });
  });

  test('tanpa generator → fail-closed pesan jujur', () async {
    final tool = NlToSqlTool(allowedPaths: const []);
    final result = await tool.run(
      {'db_path': 'x.db', 'question': 'berapa kota?'},
      _ctx,
    );
    expect(result.isError, isTrue);
    expect(result.content, contains('nonaktif'));
    expect(result.content, contains('agent.nl_to_sql'));
  });

  test('execute=false → hanya SQL hasil generator, divalidasi sql_guard',
      () async {
    final (dbPath, dispose) = _makeDb();
    addTearDown(dispose);
    final tool = NlToSqlTool(
      allowedPaths: [dbPath],
      generateSql: (prompt) async {
        expect(prompt, contains('kota'));
        expect(prompt, contains('nama:TEXT'));
        return '```sql\nSELECT nama, populasi FROM kota\nWHERE populasi > 2000000\nLIMIT 50;\n```';
      },
    );
    final result = await tool.run(
      {'db_path': dbPath, 'question': 'kota dengan populasi di atas 2 juta'},
      _ctx,
    );
    expect(result.isError, isFalse);
    final payload = jsonDecode(result.content) as Map<String, dynamic>;
    expect(payload['executed'], isFalse);
    expect(payload['sql'],
        'SELECT nama, populasi FROM kota WHERE populasi > 2000000 LIMIT 50');
  });

  test('execute=true → eksekusi read-only via db_search', () async {
    final (dbPath, dispose) = _makeDb();
    addTearDown(dispose);
    final tool = NlToSqlTool(
      allowedPaths: [dbPath],
      generateSql: (prompt) async =>
          'SELECT nama FROM kota WHERE populasi > 3000000',
    );
    final result = await tool.run(
      {'db_path': dbPath, 'question': 'kota terbesar', 'execute': true},
      _ctx,
    );
    expect(result.isError, isFalse);
    final payload = jsonDecode(result.content) as Map<String, dynamic>;
    expect(payload['executed'], isTrue);
    final resultInner = payload['result'] as Map<String, dynamic>;
    expect(resultInner['rows_returned'], 1);
    expect(
      ((resultInner['results'] as List).first as Map)['nama'],
      'Jakarta',
    );
  });

  test('generator menghasilkan DDL/tulis → ditolak sql_guard', () async {
    final (dbPath, dispose) = _makeDb();
    addTearDown(dispose);
    final tool = NlToSqlTool(
      allowedPaths: [dbPath],
      generateSql: (prompt) async => 'DROP TABLE kota',
    );
    final result = await tool.run(
      {'db_path': dbPath, 'question': 'hapus tabel', 'execute': true},
      _ctx,
    );
    expect(result.isError, isTrue);
    expect(result.content, contains('ditolak sql_guard'));
  });

  test('db_path di luar allowlist → ditolak (fail-closed)', () async {
    final (dbPath, dispose) = _makeDb();
    addTearDown(dispose);
    final tool = NlToSqlTool(
      allowedPaths: const ['/tidak/ada/allowlist'],
      generateSql: (prompt) async => 'SELECT 1',
    );
    final result = await tool.run(
      {'db_path': dbPath, 'question': 'apa saja?'},
      _ctx,
    );
    expect(result.isError, isTrue);
    expect(result.content, contains('db_search_paths'));
  });

  test('generator null/error → pesan jujur', () async {
    final (dbPath, dispose) = _makeDb();
    addTearDown(dispose);
    final nullTool = NlToSqlTool(
      allowedPaths: [dbPath],
      generateSql: (prompt) async => null,
    );
    final none = await nullTool.run(
      {'db_path': dbPath, 'question': 'x'},
      _ctx,
    );
    expect(none.isError, isTrue);
    expect(none.content, contains('tidak menghasilkan SQL'));

    final failTool = NlToSqlTool(
      allowedPaths: [dbPath],
      generateSql: (prompt) async => throw StateError('provider mati'),
    );
    final fail = await failTool.run(
      {'db_path': dbPath, 'question': 'x'},
      _ctx,
    );
    expect(fail.isError, isTrue);
    expect(fail.content, contains('generator LLM gagal'));
  });

  test('komentar baris dan markdown dibuang dari balasan generator',
      () async {
    final (dbPath, dispose) = _makeDb();
    addTearDown(dispose);
    final tool = NlToSqlTool(
      allowedPaths: [dbPath],
      generateSql: (prompt) async =>
          '-- pertanyaan: jumlah kota\nSELECT COUNT(*) AS n FROM kota;',
    );
    final result = await tool.run(
      {'db_path': dbPath, 'question': 'jumlah kota', 'execute': true},
      _ctx,
    );
    expect(result.isError, isFalse);
    final payload = jsonDecode(result.content) as Map<String, dynamic>;
    expect(payload['sql'], 'SELECT COUNT(*) AS n FROM kota');
  });
}
