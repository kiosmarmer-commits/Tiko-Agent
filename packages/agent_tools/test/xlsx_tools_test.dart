import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Session session;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('xlsx_');
    session = Session(id: 's', channel: 'cli', userKey: 'u');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  ToolContext ctx() => ToolContext(session: session, workspacePath: tmp.path);

  test('roundtrip write -> read header mode', () async {
    const write = XlsxWriteTool();
    final w = await write.run({
      'path': 'laporan.xlsx',
      'sheet': 'Data',
      'rows': [
        ['nama', 'jumlah', 'aktif'],
        ['Andi', 10, true],
        ['Budi & Co <A>', 2.5, false],
      ],
    }, ctx());
    expect(w.isError, isFalse, reason: w.content);

    const read = XlsxReadTool();
    final r = await read.run({
      'path': 'laporan.xlsx',
      'sheet': 'Data',
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);
    expect(r.content, contains('nama | jumlah | aktif'));
    expect(r.content, contains('Andi | 10 | TRUE'));
    expect(r.content, contains('Budi & Co <A> | 2.5 | FALSE'));
  });

  test('list_sheets dan read tanpa header', () async {
    const write = XlsxWriteTool();
    await write.run({
      'path': 'nested/dua.xlsx',
      'rows': [
        [1, 2],
        [3, 4],
      ],
    }, ctx());

    const read = XlsxReadTool();
    final sheets = await read.run({
      'path': 'nested/dua.xlsx',
      'list_sheets': true,
    }, ctx());
    expect(sheets.content, contains('Sheet1'));

    final r = await read.run({
      'path': 'nested/dua.xlsx',
      'header': false,
    }, ctx());
    expect(r.content, contains('1 | 2'));
    expect(r.content, contains('3 | 4'));
  });

  test('fail-closed: path di luar workspace, file hilang, sheet tak dikenal',
      () async {
    const read = XlsxReadTool();
    final r1 = await read.run({
      'path': '../rahasia.xlsx',
    }, ctx());
    expect(r1.isError, isTrue);
    expect(r1.content, contains('di luar workspace'));

    final r2 = await read.run({'path': 'tidak-ada.xlsx'}, ctx());
    expect(r2.isError, isTrue);

    const write = XlsxWriteTool();
    await write.run({
      'path': 'a.xlsx',
      'rows': [
        ['x'],
      ],
    }, ctx());
    final r3 = await read.run({
      'path': 'a.xlsx',
      'sheet': 'TidakAda',
    }, ctx());
    expect(r3.isError, isTrue);
    expect(r3.content, contains('sheet tidak dikenal'));
  });

  test('write menolak rows kosong dan path di luar workspace', () async {
    const write = XlsxWriteTool();
    final r1 = await write.run({'path': 'x.xlsx', 'rows': <dynamic>[]}, ctx());
    expect(r1.isError, isTrue);
    final r2 = await write.run({
      'path': '../escape.xlsx',
      'rows': [
        ['a'],
      ],
    }, ctx());
    expect(r2.isError, isTrue);
    expect(r2.content, contains('di luar workspace'));
  });
}
