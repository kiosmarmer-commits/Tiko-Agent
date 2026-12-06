import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Session session;
  late NotebookEditTool nb;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('nb_');
    session = Session(id: 's', channel: 'cli', userKey: 'u');
    nb = NotebookEditTool(workspaceRoot: tmp.path);
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  ToolContext ctx() => ToolContext(session: session, workspacePath: tmp.path);

  Map<String, dynamic> notebookJson(String path) =>
      jsonDecode(File('${tmp.path}/$path').readAsStringSync())
          as Map<String, dynamic>;

  String cellSource(Map<String, dynamic> cell) {
    final s = cell['source'];
    return s is List ? s.join('\n') : s.toString();
  }

  test('insert -> read -> update -> delete roundtrip', () async {
    var r = await nb.run({
      'action': 'insert',
      'path': 'analisis.ipynb',
      'cell_type': 'markdown',
      'source': '# Judul\n\nintro',
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);

    r = await nb.run({
      'action': 'insert',
      'path': 'analisis.ipynb',
      'cell_type': 'code',
      'source': 'print(1)',
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);

    r = await nb.run({'action': 'read', 'path': 'analisis.ipynb'}, ctx());
    expect(r.isError, isFalse, reason: r.content);
    expect(r.content, contains('2 cell'));
    expect(r.content, contains('markdown'));
    expect(r.content, contains('code'));

    final raw = notebookJson('analisis.ipynb');
    final cells = raw['cells'] as List<dynamic>;
    expect((cells[0] as Map<String, dynamic>)['cell_type'], 'markdown');
    final code = cells[1] as Map<String, dynamic>;
    expect(code['cell_type'], 'code');
    expect(code['execution_count'], isNull);
    expect(code['outputs'], isEmpty);

    r = await nb.run({
      'action': 'update',
      'path': 'analisis.ipynb',
      'cell_index': 0,
      'source': '# Diperbarui',
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);
    final updated = (notebookJson('analisis.ipynb')['cells'] as List)[0]
        as Map<String, dynamic>;
    expect(cellSource(updated), '# Diperbarui');

    r = await nb.run({
      'action': 'delete',
      'path': 'analisis.ipynb',
      'cell_index': 1,
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);
    expect((notebookJson('analisis.ipynb')['cells'] as List).length, 1);
  });

  test('insert dengan index menyisipkan di posisi yang benar', () async {
    await nb.run({
      'action': 'insert',
      'path': 'a.ipynb',
      'source': 'satu',
    }, ctx());
    await nb.run({
      'action': 'insert',
      'path': 'a.ipynb',
      'source': 'tiga',
    }, ctx());
    final r = await nb.run({
      'action': 'insert',
      'path': 'a.ipynb',
      'source': 'dua',
      'index': 1,
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);

    final cells = notebookJson('a.ipynb')['cells'] as List<dynamic>;
    expect(cellSource(cells[1] as Map<String, dynamic>), 'dua');
  });

  test('read satu cell via cell_index', () async {
    await nb.run({
      'action': 'insert',
      'path': 'a.ipynb',
      'cell_type': 'code',
      'source': 'x = 1',
    }, ctx());
    final r = await nb.run({
      'action': 'read',
      'path': 'a.ipynb',
      'cell_index': 0,
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);
    expect(r.content, contains('x = 1'));
  });

  test('error: path di luar workspace', () async {
    final r = await nb.run({
      'action': 'read',
      'path': '../luar.ipynb',
    }, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('Path di luar workspace'));
  });

  test('error: cell_index di luar rentang', () async {
    await nb.run({
      'action': 'insert',
      'path': 'a.ipynb',
      'source': 'satu',
    }, ctx());
    final r = await nb.run({
      'action': 'update',
      'path': 'a.ipynb',
      'cell_index': 5,
      'source': 'x',
    }, ctx());
    expect(r.isError, isTrue);
  });

  test('error: cell_type tidak dikenal', () async {
    final r = await nb.run({
      'action': 'insert',
      'path': 'a.ipynb',
      'cell_type': 'rawx',
      'source': 'x',
    }, ctx());
    expect(r.isError, isTrue);
  });

  test('update code cell dengan clear_outputs membersihkan outputs', () async {
    await nb.run({
      'action': 'insert',
      'path': 'a.ipynb',
      'cell_type': 'code',
      'source': 'print(1)',
    }, ctx());
    final path = '${tmp.path}/a.ipynb';
    final raw = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
    final cells = raw['cells'] as List<dynamic>;
    (cells[0] as Map<String, dynamic>)['outputs'] = [
      {'output_type': 'stream', 'text': '1'}
    ];
    File(path).writeAsStringSync(jsonEncode(raw));

    final r = await nb.run({
      'action': 'update',
      'path': 'a.ipynb',
      'cell_index': 0,
      'source': 'print(2)',
      'clear_outputs': true,
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);

    final after = notebookJson('a.ipynb')['cells'] as List<dynamic>;
    final cell = after[0] as Map<String, dynamic>;
    expect(cellSource(cell), 'print(2)');
    expect((cell['outputs'] as List).isEmpty, isTrue);
  });
}
