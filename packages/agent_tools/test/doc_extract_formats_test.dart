import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:archive/archive.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Session session;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('doc_extract_formats');
    session = Session(id: 's', channel: 'cli', userKey: 'u');
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  ToolContext ctx() => ToolContext(session: session, workspacePath: tmp.path);

  group('DocExtractTool — PPTX (docs/102, parity markitdown)', () {
    test('slide teks <a:t> terekstrak, urut nomor slide', () async {
      final encoder = ZipEncoder();
      final ar = Archive()
        ..addFile(ArchiveFile.string(
            'ppt/slides/slide2.xml',
            '<p:sld><p:txBody><a:p><a:r><a:t>Slide kedua</a:t></a:r>'
            '<a:r><a:t>berisi dua run</a:t></a:r></a:p></p:txBody></p:sld>'))
        ..addFile(ArchiveFile.string(
            'ppt/slides/slide1.xml',
            '<p:sld><p:txBody><a:p><a:r><a:t>Judul utama</a:t></a:r>'
            '</a:p></p:txBody></p:sld>'))
        ..addFile(ArchiveFile.string(
            'ppt/slides/slide10.xml',
            '<p:sld><p:txBody><a:p><a:r><a:t>Slide sepuluh</a:t></a:r>'
            '</a:p></p:txBody></p:sld>'));
      File('${tmp.path}/deck.pptx').writeAsBytesSync(encoder.encode(ar)!);

      final res = await const DocExtractTool().run(
        {'path': 'deck.pptx'},
        ctx(),
      );
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('## Slide 1'));
      expect(res.content, contains('Judul utama'));
      expect(res.content, contains('## Slide 2'));
      expect(res.content, contains('Slide kedua\nberisi dua run'));
      // Urutan numerik: slide 10 setelah slide 2 (bukan leksikal).
      expect(res.content.indexOf('## Slide 10'),
          greaterThan(res.content.indexOf('## Slide 2')));
    });

    test('PPTX tanpa slide → error jujur', () async {
      final encoder = ZipEncoder();
      final ar = Archive()
        ..addFile(ArchiveFile.string('docProps/app.xml', '<x/>'));
      File('${tmp.path}/kosong.pptx').writeAsBytesSync(encoder.encode(ar)!);
      final res = await const DocExtractTool().run(
        {'path': 'kosong.pptx'},
        ctx(),
      );
      expect(res.isError, isTrue);
      expect(res.content, contains('PPTX'));
    });
  });

  group('DocExtractTool — HTML → Markdown (docs/102, parity markitdown)', () {
    test('heading, paragraf, list, blockquote, code', () async {
      File('${tmp.path}/page.html').writeAsStringSync('''
<html><head><title>T</title><style>.x{}</style></head>
<body>
<h1>Judul Utama</h1>
<p>Paragraf <b>pertama</b>.</p>
<ul><li>Item satu</li><li>Item dua</li></ul>
<blockquote>Kutipan bijak</blockquote>
<pre>kode mentah()</pre>
<script>console.log('dihapus')</script>
</body></html>''');
      final res = await const DocExtractTool().run(
        {'path': 'page.html'},
        ctx(),
      );
      expect(res.isError, isFalse, reason: res.content);
      expect(res.content, contains('# Judul Utama'));
      expect(res.content, contains('Paragraf pertama.'));
      expect(res.content, contains('- Item satu'));
      expect(res.content, contains('- Item dua'));
      expect(res.content, contains('> Kutipan bijak'));
      expect(res.content, contains('```\nkode mentah()\n```'));
      expect(res.content.contains('console.log'), isFalse);
      expect(res.content.contains('.x{}'), isFalse);
    });

    test('HTML tanpa konten teks → error jujur', () async {
      File('${tmp.path}/kosong.html')
          .writeAsStringSync('<html><body><img src="x.png"/></body></html>');
      final res = await const DocExtractTool().run(
        {'path': 'kosong.html'},
        ctx(),
      );
      expect(res.isError, isTrue);
      expect(res.content, contains('HTML'));
    });

    test('ekstensi tidak dikenal tetap ditolak dengan daftar format baru',
        () async {
      File('${tmp.path}/doc.rtf').writeAsStringSync('x');
      final res = await const DocExtractTool().run(
        {'path': 'doc.rtf'},
        ctx(),
      );
      expect(res.isError, isTrue);
      expect(res.content, contains('.pptx'));
      expect(res.content, contains('.html'));
    });
  });
}
