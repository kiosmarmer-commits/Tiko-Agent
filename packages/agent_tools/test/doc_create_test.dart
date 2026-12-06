import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:archive/archive.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Session session;
  late DocCreateTool doc;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('doc_');
    session = Session(id: 's', channel: 'cli', userKey: 'u');
    doc = DocCreateTool(workspaceRoot: tmp.path);
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  ToolContext ctx() => ToolContext(session: session, workspacePath: tmp.path);

  const markdown = '# Laporan <Q1>\n\nParagraf **tebal** dan `kode`.\n\n'
      '- item satu\n- item dua\n\n```\npotongan kode\n```\n';

  test('markdown -> html berisi teks ter-escape dan struktur', () async {
    final r = await doc.run({
      'path': 'laporan.html',
      'markdown': markdown,
      'title': 'Laporan Q1',
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);
    expect(r.content, startsWith('OK html'));

    final html = File('${tmp.path}/laporan.html').readAsStringSync();
    expect(html, contains('<h1>Laporan &lt;Q1&gt;</h1>'));
    expect(html, contains('<strong>tebal</strong>'));
    expect(html, contains('<code>kode</code>'));
    expect(html, contains('<li>item satu</li>'));
    expect(html, contains('potongan kode'));
  });

  test('markdown -> docx: document.xml di dalam ZIP berisi konten', () async {
    final r = await doc.run({
      'path': 'laporan.docx',
      'markdown': markdown,
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);

    final bytes = File('${tmp.path}/laporan.docx').readAsBytesSync();
    final archive = ZipDecoder().decodeBytes(bytes);
    final document = archive.findFile('word/document.xml');
    expect(document, isNotNull);
    final xml = String.fromCharCodes(document!.content);
    expect(xml, contains('Laporan &lt;Q1&gt;'));
    expect(xml, contains('tebal'));
    expect(xml, contains('potongan kode'));
  });

  test('markdown -> pdf: header, footer, dan backup .bak', () async {
    final first = await doc.run({
      'path': 'laporan.pdf',
      'markdown': markdown,
    }, ctx());
    expect(first.isError, isFalse, reason: first.content);

    final bytes = File('${tmp.path}/laporan.pdf').readAsBytesSync();
    final header = String.fromCharCodes(bytes.sublist(0, 8));
    expect(header, '%PDF-1.4');
    final tail = String.fromCharCodes(bytes.sublist(bytes.length - 6));
    expect(tail, '%%EOF\n');

    final second = await doc.run({
      'path': 'laporan.pdf',
      'markdown': '# Revisi',
    }, ctx());
    expect(second.isError, isFalse, reason: second.content);
    expect(File('${tmp.path}/laporan.pdf.bak').existsSync(), isTrue);
    expect(File('${tmp.path}/laporan.pdf.bak').lengthSync(), bytes.length);
  });

  test('format diambil dari ekstensi file', () async {
    final r = await doc.run({
      'path': 'out.html',
      'markdown': '# Dari ekstensi',
    }, ctx());
    expect(r.isError, isFalse, reason: r.content);
    expect(r.content, startsWith('OK html'));
  });

  test('error: ekstensi tidak dikenal', () async {
    final r = await doc.run({
      'path': 'out.xyz',
      'markdown': '# x',
    }, ctx());
    expect(r.isError, isTrue);
  });

  test('error: markdown dan source tidak diisi', () async {
    final r = await doc.run({'path': 'out.html'}, ctx());
    expect(r.isError, isTrue);
  });

  test('error: path di luar workspace', () async {
    final r = await doc.run({
      'path': '../luar.html',
      'markdown': '# x',
    }, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('Path di luar workspace'));
  });
}
