// docs/67 (parity Portkey `strategy.mode: conditional`) — routing
// kondisional rule-based: kriteria AND deterministik, fail-open pada regex
// invalid, rule pertama yang cocok menang.
import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  group('ConditionalRule (docs/67)', () {
    test('tanpa kriteria: catch-all (cocok dengan semuanya)', () {
      final rule = ConditionalRule(provider: 'beta');
      expect(rule.matches(''), isTrue);
      expect(rule.matches('apa saja'), isTrue);
    });

    test('contains case-insensitive (AND antar frasa)', () {
      final rule = ConditionalRule(
        provider: 'beta',
        contains: ['laporan', 'penjualan'],
      );
      expect(rule.matches('Tolong buat LAPORAN penjualan Q4'), isTrue);
      expect(rule.matches('laporan stok'), isFalse);
    });

    test('min_len / max_len inklusif', () {
      final rule = ConditionalRule(provider: 'beta', minLen: 5, maxLen: 10);
      expect(rule.matches('12345'), isTrue);
      expect(rule.matches('1234567890'), isTrue);
      expect(rule.matches('1234'), isFalse);
      expect(rule.matches('12345678901'), isFalse);
    });

    test('regex match', () {
      final rule = ConditionalRule(
        provider: 'beta',
        regex: r'^(halo|hai)\b',
      );
      expect(rule.matches('Halo agent'), isTrue);
      expect(rule.matches('selamat pagi'), isFalse);
    });

    test('regex aneh: matches tidak pernah melempar (fail-open)', () {
      // Semantik RegExp engine bisa lenient pada pattern rusak (diperlakukan
      // literal) — yang dijamin kontrak: tidak melempar dan selalu bool.
      for (final pattern in ['[unclosed', '(', '*x', '(?P<', '\\']) {
        final rule = ConditionalRule(provider: 'beta', regex: pattern);
        expect(() => rule.matches('apa pun'), returnsNormally);
      }
    });

    test('regex valid tapi tidak match: false', () {
      final rule = ConditionalRule(provider: 'beta', regex: r'^\d+$');
      expect(rule.matches('apa pun'), isFalse);
      expect(rule.matches('123'), isTrue);
    });

    test('kriteria bergabung AND', () {
      final rule = ConditionalRule(
        provider: 'beta',
        contains: ['ringkas'],
        minLen: 10,
      );
      expect(rule.matches('tolong ringkas dokumen ini'), isTrue);
      expect(rule.matches('ringkas'), isFalse);
    });
  });

  group('ConditionalRouter (docs/67)', () {
    test('rule pertama yang cocok menang', () {
      final router = ConditionalRouter([
        ConditionalRule(provider: 'cepat', contains: ['cek status']),
        ConditionalRule(provider: 'berat', minLen: 100),
      ]);
      expect(router.match('cek status server'), 'cepat');
      expect(router.match('cek status yang panjang ' * 10), 'cepat');
      expect(
        router.match('a' * 150),
        'berat',
      );
    });

    test('tanpa rule cocok: null (fail-open ke router biasa)', () {
      final router = ConditionalRouter([
        ConditionalRule(provider: 'berat', minLen: 1000),
      ]);
      expect(router.match('teks pendek'), isNull);
    });

    test('tanpa rule: null', () {
      expect(const ConditionalRouter([]).match('apa saja'), isNull);
    });
  });
}
