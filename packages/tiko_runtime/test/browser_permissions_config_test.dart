import 'package:test/test.dart';
import 'package:tiko_runtime/src/tiko_config.dart';

void main() {
  group('TikoConfig.parse — browser.permissions', () {
    test('tanpa section browser → semua preset izin aktif (kompatibel)', () {
      final (cfg, issues) = TikoConfig.parse('''
agent:
  max_iterations: 20
''');
      expect(issues, isEmpty);
      expect(cfg.browserReadUrl, isTrue);
      expect(cfg.browserExecuteUrl, isTrue);
      expect(cfg.browserDownloadUrl, isTrue);
    });

    test('section browser.permissions diparse ke tiga preset', () {
      final (cfg, issues) = TikoConfig.parse('''
browser:
  permissions:
    read_url: true
    execute_url: false
    download_url: false
''');
      expect(issues, isEmpty);
      expect(cfg.browserReadUrl, isTrue);
      expect(cfg.browserExecuteUrl, isFalse);
      expect(cfg.browserDownloadUrl, isFalse);
    });

    test('nilai non-bool → default true (bukan fail-closed config lama)', () {
      final (cfg, issues) = TikoConfig.parse('''
browser:
  permissions:
    read_url: "ya"
''');
      expect(issues, isEmpty);
      expect(cfg.browserReadUrl, isTrue);
    });
  });
}
