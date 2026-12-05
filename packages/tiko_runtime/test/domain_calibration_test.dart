import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

void main() {
  group('DomainCalibration (S10)', () {
    test('tanpa sampel: keandalan netral 0.5, tanpa kebijakan', () {
      final cal = DomainCalibration();
      expect(cal.reliability('shell_run'), 0.5);
      expect(cal.hasEnoughSamples('shell_run'), isFalse);
      expect(cal.requiresVerification('shell_run'), isFalse);
      expect(cal.advisoryBlock(), isNull);
      expect(cal.report().entries, isEmpty);
    });

    test('keandalan mengikuti shrinkage Laplace (succ+1)/(n+2)', () {
      final cal = DomainCalibration();
      cal.observe('web_fetch', false);
      cal.observe('web_fetch', false);
      cal.observe('web_fetch', false);
      cal.observe('web_fetch', false);
      cal.observe('web_fetch', true);
      expect(cal.hasEnoughSamples('web_fetch'), isTrue);
      expect(cal.reliability('web_fetch'), closeTo(5 / 7, 1e-9));
    });

    test('domain buruk (>= minSamples, keandalan < 0.5) \u2192 verifikasi wajib',
        () {
      final cal = DomainCalibration();
      cal.observe('mcp_lain', false);
      cal.observe('mcp_lain', true);
      cal.observe('mcp_lain', true);
      cal.observe('mcp_lain', true);
      cal.observe('mcp_lain', true);
      expect(cal.reliability('mcp_lain'), closeTo(2 / 7, 1e-9));
      expect(cal.requiresVerification('mcp_lain'), isTrue);
    });

    test('domain andal \u2192 otonom (tanpa verifikasi wajib)', () {
      final cal = DomainCalibration();
      for (var i = 0; i < 5; i++) {
        cal.observe('shell_run', false);
      }
      expect(cal.requiresVerification('shell_run'), isFalse);
    });

    test('di bawah minSamples: gagal terus pun belum memicu kebijakan', () {
      final cal = DomainCalibration();
      for (var i = 0; i < 4; i++) {
        cal.observe('mcp_raw', true);
      }
      expect(cal.reliability('mcp_raw'), closeTo(1 / 6, 1e-9));
      expect(cal.hasEnoughSamples('mcp_raw'), isFalse);
      expect(cal.requiresVerification('mcp_raw'), isFalse);
    });

    test('observasi tidak valid (tool kosong) diabaikan', () {
      final cal = DomainCalibration();
      cal.observe('   ', true);
      cal.observe('', false);
      expect(cal.hasEnoughSamples(''), isFalse);
      expect(cal.hasEnoughSamples('   '), isFalse);
    });

    test('advisoryBlock null bila tidak ada domain bermasalah', () {
      final cal = DomainCalibration();
      for (var i = 0; i < 5; i++) {
        cal.observe('shell_run', false);
      }
      expect(cal.advisoryBlock(), isNull);
    });

    test('advisoryBlock membawa header, nama domain, dan keandalan', () {
      final cal = DomainCalibration();
      for (var i = 0; i < 5; i++) {
        cal.observe('web_fetch', true);
      }
      for (var i = 0; i < 5; i++) {
        cal.observe('shell_run', false);
      }
      final block = cal.advisoryBlock();
      expect(block, isNotNull);
      expect(block!, contains('[KALIBRASI DOMAIN'));
      expect(block, contains('web_fetch'));
      expect(block, contains('WAJIB verifikasi'));
      expect(block, isNot(contains('shell_run')));
    });

    test('domain diurutkan alfabetis dalam advisoryBlock (deterministik)',
        () {
      final cal = DomainCalibration();
      for (var i = 0; i < 5; i++) {
        cal.observe('zeta_tool', true);
        cal.observe('alpha_tool', true);
      }
      final block = cal.advisoryBlock()!;
      expect(block.indexOf('alpha_tool'), lessThan(block.indexOf('zeta_tool')));
    });

    test('report hanya memuat domain bermasalah dengan metrik lengkap', () {
      final cal = DomainCalibration();
      for (var i = 0; i < 5; i++) {
        cal.observe('web_fetch', true);
      }
      for (var i = 0; i < 5; i++) {
        cal.observe('shell_run', false);
      }
      final report = cal.report();
      expect(report.entries, hasLength(1));
      final entry = report.entries.single;
      expect(entry['domain'], 'web_fetch');
      expect(entry['attempts'], 5);
      expect(entry['reliability'], closeTo(1 / 7, 1e-9));
      expect(report.toJson()['domains'], hasLength(1));
    });

    test('jendela observasi di-cap (hanya 64 outcome terakhir dihitung)', () {
      final cal = DomainCalibration();
      for (var i = 0; i < 60; i++) {
        cal.observe('tool_x', true);
      }
      for (var i = 0; i < 10; i++) {
        cal.observe('tool_x', false);
      }
      expect(cal.reliability('tool_x'), closeTo(11 / 66, 1e-9));
    });
  });
}
