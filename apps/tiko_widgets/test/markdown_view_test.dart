import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tiko_widgets/src/gen_ui_view.dart';
import 'package:tiko_widgets/src/markdown_view.dart';

Widget host(String text) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(child: TikoMarkdownView(text: text)),
  ),
);

bool _hasMarkedSpan(InlineSpan span) {
  if (span is! TextSpan) return false;
  if (span.style?.backgroundColor != null) return true;
  return span.children?.any(_hasMarkedSpan) ?? false;
}

void main() {
  group('MdSyntax.highlight', () {
    final base = const TextStyle(fontSize: 13);

    List<TextSpan> hl(String code, String? lang) => MdSyntax.highlight(
      code,
      lang,
      base: base,
      commentColor: const Color(0xFF7F848E),
      stringColor: const Color(0xFF98C379),
      keywordColor: const Color(0xFF61AFEF),
      numberColor: const Color(0xFFD19A66),
    );

    test('kata kunci dart berwarna, identifier biasa tidak', () {
      final spans = hl('final x = 1;', 'dart');
      final kw = spans.firstWhere((s) => s.text == 'final');
      expect(kw.style?.color, const Color(0xFF61AFEF));
      final id = spans.firstWhere((s) => s.text == 'x');
      expect(id.style?.color, isNull);
    });

    test('string dan angka berwarna', () {
      final spans = hl('var s = "halo"; var n = 42;', 'dart');
      final str = spans.firstWhere((s) => s.text == '"halo"');
      expect(str.style?.color, const Color(0xFF98C379));
      final num = spans.firstWhere((s) => s.text == '42');
      expect(num.style?.color, const Color(0xFFD19A66));
    });

    test('komentar baris penuh berwarna (c-family)', () {
      final spans = hl('// catatan', 'dart');
      expect(spans, hasLength(1));
      expect(spans.single.style?.color, const Color(0xFF7F848E));
    });

    test('komentar python (#) dan sql (-)', () {
      final py = hl('# catatan', 'python');
      expect(py.single.style?.color, const Color(0xFF7F848E));
      final sql = hl('SELECT 1 -- ambil', 'sql');
      final kw = sql.firstWhere((s) => s.text == 'SELECT');
      expect(kw.style?.color, const Color(0xFF61AFEF));
      expect(sql.last.text, '-- ambil');
      expect(sql[sql.length - 2].text, ' ');
    });

    test('string berisi // tetap string (bukan komentar)', () {
      final spans = hl('var u = "http://x";', 'dart');
      final str = spans.firstWhere((s) => s.text == '"http://x"');
      expect(str.style?.color, const Color(0xFF98C379));
    });

    test('bahasa tidak dikenal: string/angka tetap, tanpa kata kunci', () {
      final spans = hl('foo "s" 7', null);
      final str = spans.firstWhere((s) => s.text == '"s"');
      expect(str.style?.color, const Color(0xFF98C379));
      final id = spans.firstWhere((s) => s.text == 'foo');
      expect(id.style?.color, isNull);
    });
  });

  group('parseMarkdownBlocks', () {
    test('heading, paragraf, dan kode terpisah', () {
      final blocks = parseMarkdownBlocks(
        '# Judul\n\nparagraf\n\n```dart\nprint(1);\n```',
      );
      expect(blocks, hasLength(3));
      expect((blocks[0] as MdHeading).level, 1);
      expect((blocks[0] as MdHeading).text, 'Judul');
      expect(blocks[1], isA<MdParagraph>());
      final code = blocks[2] as MdCode;
      expect(code.lang, 'dart');
      expect(code.code, 'print(1);');
    });

    test('code fence tanpa penutup tetap jadi blok (fail-open)', () {
      final blocks = parseMarkdownBlocks('```python\nx = 1\n');
      expect(blocks, hasLength(1));
      final code = blocks.single as MdCode;
      expect(code.lang, 'python');
      expect(code.code, 'x = 1');
    });

    test('bullet dan ordered list dengan lanjutan baris', () {
      final blocks = parseMarkdownBlocks(
        '- satu\n  dua lanjutan\n\n1. pertama\n2. kedua',
      );
      expect(blocks, hasLength(2));
      final bullet = blocks[0] as MdList;
      expect(bullet.ordered, isFalse);
      expect(bullet.items, ['satu dua lanjutan']);
      expect(bullet.checked, [null]);
      final ordered = blocks[1] as MdList;
      expect(ordered.ordered, isTrue);
      expect(ordered.items, ['pertama', 'kedua']);
    });

    test('task list GFM: [ ] dan [x] terdeteksi, marker dibuang dari teks', () {
      final blocks = parseMarkdownBlocks(
        '- [ ] beli kopi\n- [x] bayar listrik\n- biasa',
      );
      final list = blocks.single as MdList;
      expect(list.items, ['beli kopi', 'bayar listrik', 'biasa']);
      expect(list.checked, [false, true, null]);
    });

    test('gambar standalone menjadi blok MdImage', () {
      final blocks = parseMarkdownBlocks(
        '![logo tiko](https://contoh.dev/logo.png)',
      );
      final image = blocks.single as MdImage;
      expect(image.url, 'https://contoh.dev/logo.png');
      expect(image.alt, 'logo tiko');
    });

    test('tabel sederhana', () {
      final blocks = parseMarkdownBlocks(
        'nama | nilai\n--- | ---\nsatu | 1\ndua | 2',
      );
      expect(blocks, hasLength(1));
      final table = blocks.single as MdTable;
      expect(table.header, ['nama', 'nilai']);
      expect(table.rows, [
        ['satu', '1'],
        ['dua', '2'],
      ]);
    });

    test('blockquote', () {
      final blocks = parseMarkdownBlocks('> baris satu\n> baris dua');
      expect(blocks, hasLength(1));
      expect((blocks.single as MdQuote).text, 'baris satu baris dua');
    });

    test('tabel lebih dari 6 kolom tidak dibuang oleh parser', () {
      final header = List.generate(8, (i) => 'kolom${i + 1}').join(' | ');
      final row = List.generate(8, (i) => 'v${i + 1}').join(' | ');
      final blocks = parseMarkdownBlocks(
        '$header\n--- | --- | --- | --- | --- | --- | --- | ---\n$row',
      );
      final table = blocks.single as MdTable;
      expect(table.header, hasLength(8));
      expect(table.rows.single, hasLength(8));
    });

    testWidgets('tabel 8 kolom dirender semua dengan scroll horizontal', (
      tester,
    ) async {
      final header = List.generate(8, (i) => 'kolom${i + 1}').join(' | ');
      final row = List.generate(8, (i) => 'v${i + 1}').join(' | ');
      await tester.pumpWidget(
        host('$header\n--- | --- | --- | --- | --- | --- | --- | ---\n$row'),
      );
      expect(find.text('kolom8'), findsOneWidget);
      expect(find.text('v8'), findsOneWidget);
      expect(find.byType(SelectableText), findsNWidgets(16));
    });

    test('teks mentah tanpa throw', () {
      final blocks = parseMarkdownBlocks('[[[((( ))]]] \\\\ \\u0007');
      expect(blocks, isNotEmpty);
    });
  });

  group('buildInlineSpans', () {
    late TextStyle base, code, link;
    setUp(() {
      base = const TextStyle(fontSize: 14);
      code = base.copyWith(fontFamily: 'monospace');
      link = base.copyWith(color: Colors.blue);
    });

    test('bold, italic, inline code, link', () {
      final span = buildInlineSpans(
        '**tebal** biasa `kode` *itik* [label](https://x.dev)',
        base: base,
        codeStyle: code,
        linkStyle: link,
      );
      final texts = span.children!.map((c) => (c as TextSpan).text);
      expect(texts, contains('tebal'));
      expect(texts, contains('kode'));
      expect(texts, contains('itik'));
      expect(texts, contains('label'));
      final bold = span.children!.first as TextSpan;
      expect(bold.style!.fontWeight, FontWeight.w700);
    });

    test('markup tak berpasangan dirender apa adanya', () {
      final span = buildInlineSpans(
        'buka ** saja / pakai tanpa penutup',
        base: base,
        codeStyle: code,
        linkStyle: link,
      );
      final all = span.children!.map((c) => (c as TextSpan).text).join('');
      expect(all, 'buka ** saja / pakai tanpa penutup');
    });

    test('strikethrough ~~teks~~ dan link tidak tertukar', () {
      final span = buildInlineSpans(
        '~~hapus~~ dan [label](https://x.dev) ![alt](https://x.dev/i.png)',
        base: base,
        codeStyle: code,
        linkStyle: link,
      );
      final spans = span.children!;
      final strike = spans
          .map((c) => c is TextSpan ? c : null)
          .nonNulls
          .singleWhere((s) => s.text == 'hapus');
      expect(strike.style!.decoration, TextDecoration.lineThrough);
      expect(
        spans.map((c) => c is TextSpan ? c.text : null),
        contains('label'),
      );
      expect(spans.whereType<WidgetSpan>(), hasLength(1));
    });

    test('link biasa tidak ikut tertelan pola gambar', () {
      final span = buildInlineSpans(
        '[label](https://x.dev)',
        base: base,
        codeStyle: code,
        linkStyle: link,
      );
      expect(span.children!.whereType<WidgetSpan>(), isEmpty);
      expect(
        span.children!.map((c) => c is TextSpan ? c.text : null),
        contains('label'),
      );
    });
  });

  group('TikoMarkdownView (widget)', () {
    testWidgets('heading dan paragraf tampil', (tester) async {
      await tester.pumpWidget(host('# Judul\n\nisi paragraf'));
      expect(find.text('Judul'), findsOneWidget);
      expect(find.text('isi paragraf'), findsOneWidget);
    });

    testWidgets('code block punya tombol salin dan menyalin ke clipboard', (
      tester,
    ) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String? ?? '');
            return null;
          }
          return null;
        },
      );
      await tester.pumpWidget(host('```dart\nprint(1);\n```'));
      expect(find.byKey(const Key('md-code-copy')), findsOneWidget);
      await tester.tap(find.byKey(const Key('md-code-copy')));
      await tester.pump();
      expect(copied, ['print(1);']);
      expect(find.text('Kode tersalin'), findsOneWidget);
    });

    testWidgets('list dan table dirender', (tester) async {
      await tester.pumpWidget(
        host('- satu\n- dua\n\ncol1 | col2\n--- | ---\na | b'),
      );
      expect(find.textContaining('satu'), findsOneWidget);
      expect(find.text('col1'), findsOneWidget);
      expect(find.text('b'), findsOneWidget);
    });
  });

  testWidgets('GenUiMessageView merender markdown non-genui', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: GenUiMessageView(text: '## Ringkasan\n\njawaban akhir'),
        ),
      ),
    );
    expect(find.text('Ringkasan'), findsOneWidget);
    expect(find.text('jawaban akhir'), findsOneWidget);
  });

  testWidgets('GenUiMessageView dengan blok genui tetap berfungsi', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: GenUiMessageView(
            text:
                'sebelum\n```genui\n{"type": "text", '
                '"text": "hasil genui", "style": "body"}\n```\n',
          ),
        ),
      ),
    );
    expect(find.text('hasil genui'), findsOneWidget);
    expect(find.text('sebelum'), findsOneWidget);
  });
  group('applyQueryHighlight', () {
    const base = TextStyle(fontSize: 14);
    final hi = base.copyWith(backgroundColor: Colors.orange);

    test('query kosong → span apa adanya', () {
      final span = const TextSpan(text: 'Halo', style: base);
      expect(identical(applyQueryHighlight(span, '  ', hi), span), isTrue);
    });

    test('tidak ada cocok → span sama', () {
      final span = const TextSpan(text: 'Halo', style: base);
      final out = applyQueryHighlight(span, 'xyz', hi);
      expect(out.children, isNull);
      expect(out.text, 'Halo');
    });

    test('satu cocok dipecah tiga bagian, gaya merge', () {
      final out = applyQueryHighlight(
        const TextSpan(text: 'Buat FILE x', style: base),
        'file',
        hi,
      );
      final texts = out.children!.map((c) => (c as TextSpan).text).toList();
      expect(texts, ['Buat ', 'FILE', ' x']);
      final mid = out.children![1] as TextSpan;
      expect(mid.style!.backgroundColor, Colors.orange);
      expect((out.children![0] as TextSpan).style!.backgroundColor, isNull);
    });

    test('rekursif ke anak kontainer', () {
      final out = applyQueryHighlight(
        const TextSpan(
          style: base,
          children: [
            TextSpan(text: 'tanpa '),
            TextSpan(text: 'data cocok di sini'),
          ],
        ),
        'cocok',
        hi,
      );
      final second = out.children![1] as TextSpan;
      expect(second.children!.length, greaterThan(1));
    });
  });

  testWidgets('TikoMarkdownView dengan highlightQuery menandai istilah', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TikoMarkdownView(
              text: 'Paragraf tentang penjualan.',
              highlightQuery: 'penjualan',
            ),
          ),
        ),
      ),
    );
    final rich = tester.widget<SelectableText>(
      find.byType(SelectableText).first,
    );
    expect(_hasMarkedSpan(rich.textSpan!), isTrue);
  });

  testWidgets('TikoMarkdownView tanpa highlightQuery tidak menandai', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TikoMarkdownView(text: 'Paragraf tentang penjualan.'),
          ),
        ),
      ),
    );
    final rich = tester.widget<SelectableText>(
      find.byType(SelectableText).first,
    );
    expect(_hasMarkedSpan(rich.textSpan!), isFalse);
  });

  group('GenUiView form initial values', () {
    testWidgets('submit menyertakan nilai awal field yang tidak diedit', (
      tester,
    ) async {
      String? actionId;
      Map<String, dynamic>? submitted;
      const message = '''
```genui
{
  "type": "form",
  "id": "profile",
  "title": "Profil",
  "fields": [
    {"name": "name", "label": "Nama", "kind": "text", "initial": "Dina"},
    {"name": "age", "label": "Usia", "kind": "number", "initial": "25"},
    {"name": "city", "label": "Kota", "kind": "select", "options": ["Bandung", "Jakarta"], "initial": "Jakarta"}
  ]
}
```
''';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GenUiMessageView(
              text: message,
              onAction: (id, values) {
                actionId = id;
                submitted = values;
              },
            ),
          ),
        ),
      );

      expect(find.text('Dina'), findsOneWidget);
      expect(find.text('25'), findsOneWidget);
      expect(find.text('Jakarta'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Kirim'));
      await tester.pump();

      expect(actionId, 'profile');
      expect(submitted, {
        'name': 'Dina',
        'age': '25',
        'city': 'Jakarta',
      });
    });
  });

  group('GenUiView line chart repaint', () {
    testWidgets('data titik yang berubah dengan jumlah sama dicat ulang', (
      tester,
    ) async {
      const beforeMessage = '''
```genui
{
  "type": "chart",
  "chart": "line",
  "points": [
    {"label": "A", "value": 0},
    {"label": "B", "value": 10},
    {"label": "C", "value": 5}
  ]
}
```
''';
      const afterMessage = '''
```genui
{
  "type": "chart",
  "chart": "line",
  "points": [
    {"label": "A", "value": 0},
    {"label": "B", "value": 5},
    {"label": "C", "value": 10}
  ]
}
```
''';
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: GenUiMessageView(text: beforeMessage)),
        ),
      );
      final oldPainter = tester
          .widget<CustomPaint>(find.byKey(const ValueKey('genui_line_chart')))
          .painter!;

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: GenUiMessageView(text: afterMessage)),
        ),
      );
      final newPainter = tester
          .widget<CustomPaint>(find.byKey(const ValueKey('genui_line_chart')))
          .painter!;

      expect(newPainter.shouldRepaint(oldPainter), isTrue);
    });
  });

}
