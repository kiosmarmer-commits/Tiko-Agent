import 'package:test/test.dart';
import 'package:tiko_tui/tiko_tui.dart';

void main() {
  group('TuiTheme.panel', () {
    final theme = const TuiTheme();

    test('semua baris panel sama panjang (sudut sejajar)', () {
      for (final width in [20, 40, 76]) {
        final lines = theme.panel('Judul', ['baris satu', 'dua'], width: width);
        expect(
          lines.map((l) => l.length),
          everyElement(width),
          reason: 'width=$width: ${lines.join('\n')}',
        );
      }
    });

    test('heading panjang dipotong tanpa merusak bingkai', () {
      final heading = 'H' * 100;
      final lines = theme.panel(heading, const ['isi'], width: 30);
      expect(lines.map((l) => l.length), everyElement(30));
      expect(lines.first.startsWith('┌─ '), isTrue);
      expect(lines.first.endsWith('┐'), isTrue);
    });
  });
}
