import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tiko_widgets/src/markdown_view.dart';

Widget host(String text) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(child: TikoMarkdownView(text: text)),
  ),
);

void main() {
  group('UI-UX-06: display math (dua dolar)', () {
    test('satu baris display math menjadi blok MdMath', () {
      final blocks = parseMarkdownBlocks('Sebelum\n\$\$E=mc^2\$\$\nSesudah');
      expect(blocks, hasLength(3));
      expect(blocks[1], isA<MdMath>());
      expect((blocks[1] as MdMath).expr, 'E=mc^2');
    });

    test('fence dua dolar multi-baris digabung menjadi satu blok', () {
      final blocks = parseMarkdownBlocks(
        '\$\$\na^2 + b^2 = c^2\n\\int_0^1 x dx\n\$\$',
      );
      expect(blocks, hasLength(1));
      expect((blocks[0] as MdMath).expr, 'a^2 + b^2 = c^2\n\\int_0^1 x dx');
    });

    test('fence tak tertutup tetap dirender (fail-open)', () {
      final blocks = parseMarkdownBlocks('\$\$\nx = 1');
      expect(blocks, hasLength(1));
      expect(blocks[0], isA<MdMath>());
    });

    testWidgets('blok math dirender sebagai monospace dalam kotak', (
      tester,
    ) async {
      await tester.pumpWidget(host('Sebelum\n\$\$E=mc^2\$\$'));
      expect(find.text('E=mc^2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('UI-UX-06: inline math (satu dolar)', () {
    TextSpan spansOf(String text) => buildInlineSpans(
      text,
      base: const TextStyle(fontSize: 14),
      codeStyle: const TextStyle(backgroundColor: Color(0xFF112233)),
      linkStyle: const TextStyle(color: Color(0xFF4488CC)),
    );

    bool hasCodeBg(InlineSpan s) =>
        s is TextSpan && s.style?.backgroundColor != null;

    test('inline math diberi gaya code', () {
      final span = spansOf('Luas \$A = pi r^2\$ rumus');
      expect(span.children!.any(hasCodeBg), isTrue);
      final styled = span.children!.whereType<TextSpan>().firstWhere(hasCodeBg);
      expect(styled.text, 'A = pi r^2');
    });

    test(
      'harga dengan dua dolar terpisah BUKAN math (anti false positive)',
      () {
        final span = spansOf('Harga \$5 dan \$10 total');
        final styled = span.children!
            .whereType<TextSpan>()
            .where(hasCodeBg)
            .toList();
        expect(styled, isEmpty);
      },
    );

    test('backtick code tetap diprioritaskan di atas math', () {
      final span = spansOf('tulis \`\$x\$\` literal');
      final styled = span.children!
          .whereType<TextSpan>()
          .where(hasCodeBg)
          .map((s) => s.text)
          .toList();
      expect(styled, contains('\$x\$'));
    });
  });
}
