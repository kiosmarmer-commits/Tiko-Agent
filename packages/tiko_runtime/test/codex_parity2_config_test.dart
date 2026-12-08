// C7 + C4 + C2 (docs/40) — test config: presets (ala Codex profile),
// mcp.lazy_start, dan sandbox.network_proxy.
import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

const _baseConfig = '''
providers:
  default_chat: local
  chat:
    local:
      type: openai_compat
      base_url: "http://127.0.0.1:11434/v1"
      model: m
    fast:
      type: openai_compat
      base_url: "http://127.0.0.1:11435/v1"
      model: f
presets:
  fast:
    provider: fast
  trusted:
    provider: local
    security_profile: trusted_workspace
''';

void main() {
  group('C7 presets (docs/40)', () {
    test('preset diterapkan: provider di-overlay', () {
      final (cfg, issues) = TikoConfig.parse(_baseConfig, preset: 'fast');
      expect(cfg.defaultProvider, 'fast');
      // Issue non-fatal info preset diterapkan boleh ada, tidak boleh fatal.
      expect(issues.where((i) => i.fatal), isEmpty);
    });

    test('preset dengan security_profile di-overlay', () {
      final (cfg, _) = TikoConfig.parse(_baseConfig, preset: 'trusted');
      expect(cfg.defaultProvider, 'local');
      expect(cfg.securityProfile, 'trusted_workspace');
    });

    test('tanpa preset: perilaku lama', () {
      final (cfg, _) = TikoConfig.parse(_baseConfig);
      expect(cfg.defaultProvider, 'local');
      expect(cfg.securityProfile, isNot('trusted_workspace'));
    });

    test('preset tidak ditemukan: non-fatal, config dipakai apa adanya', () {
      final (cfg, issues) = TikoConfig.parse(_baseConfig, preset: 'nope');
      expect(cfg.defaultProvider, 'local');
      expect(issues.where((i) => i.fatal), isEmpty);
      expect(
        issues.any(
          (i) => i.path == 'presets.nope' && i.message.contains('tidak'),
        ),
        isTrue,
      );
    });

    test('load(path) meneruskan preset ke parse', () {
      final dir = Directory.systemTemp.createTempSync('tiko-preset-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/agent.yaml');
      file.writeAsStringSync(_baseConfig);
      final (cfg, issues) = TikoConfig.load(file.path, preset: 'fast');
      expect(cfg.defaultProvider, 'fast');
      expect(issues.where((i) => i.fatal), isEmpty);
    });
  });

  group('C4 mcp.lazy_start (docs/40)', () {
    test('default false (start saat boot, perilaku lama)', () {
      final (cfg, _) = TikoConfig.parse(_baseConfig);
      expect(cfg.mcpLazyStart, isFalse);
    });

    test('mcp.lazy_start: true ter-parse', () {
      final (cfg, issues) = TikoConfig.parse('''
$_baseConfig
mcp:
  lazy_start: true
''');
      expect(cfg.mcpLazyStart, isTrue);
      expect(issues.where((i) => i.fatal), isEmpty);
    });

    test('mcp.lazy_start non-boolean: issue non-fatal, default false', () {
      final (cfg, issues) = TikoConfig.parse('''
$_baseConfig
mcp:
  lazy_start: "ya"
''');
      expect(cfg.mcpLazyStart, isFalse);
      expect(
        issues.any((i) => i.path == 'mcp.lazy_start'),
        isTrue,
      );
      expect(issues.where((i) => i.fatal), isEmpty);
    });
  });

  group('C2 sandbox.network_proxy (docs/40)', () {
    test('default kosong = perilaku lama', () {
      final (cfg, _) = TikoConfig.parse(_baseConfig);
      expect(cfg.sandboxNetworkProxy, '');
    });

    test('URL http ter-parse', () {
      final (cfg, issues) = TikoConfig.parse('''
$_baseConfig
sandbox:
  network_proxy: "http://proxy.local:3128"
''');
      expect(cfg.sandboxNetworkProxy, 'http://proxy.local:3128');
      expect(issues.where((i) => i.fatal), isEmpty);
    });

    test('socks5 diterima', () {
      final (cfg, _) = TikoConfig.parse('''
$_baseConfig
sandbox:
  network_proxy: "socks5://127.0.0.1:9050"
''');
      expect(cfg.sandboxNetworkProxy, 'socks5://127.0.0.1:9050');
    });

    test('prefix tidak valid: issue + fallback kosong', () {
      final (cfg, issues) = TikoConfig.parse('''
$_baseConfig
sandbox:
  network_proxy: "ftp://proxy.local"
''');
      expect(cfg.sandboxNetworkProxy, '');
      expect(issues.any((i) => i.path == 'sandbox.network_proxy'), isTrue);
      expect(issues.where((i) => i.fatal), isEmpty);
    });
  });
}
