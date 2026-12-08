import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// F4 (docs/36) — wiring plugin bundle: hook dari `.tiko-plugin.yaml`
/// divalidasi dengan kontrak yang sama seperti `hooks:` config
/// (HookRuleConfig.validateJson → fromJson); entri invalid dilewati.
void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('plugin-bundle-hooks-');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  test('hook bundle valid lolos HookRuleConfig.validateJson + fromJson',
      () async {
    await File('${temp.path}/.tiko-plugin.yaml').writeAsString('''
name: pack
hooks:
  - event: session.titled
    script: hooks/notify.sh
    timeout_sec: 20
    env:
      WHO: tiko
''');
    final bundle = PluginBundle.load(temp.path)!;
    expect(bundle.hooks, hasLength(1));
    final hookJson = Map<String, dynamic>.from(bundle.hooks.first);
    expect(HookRuleConfig.validateJson(hookJson), isEmpty);
    final rule = HookRuleConfig.fromJson(hookJson);
    expect(rule.event, 'session.titled');
    expect(rule.script, 'hooks/notify.sh');
    expect(rule.timeoutSec, 20);
    expect(rule.env['WHO'], 'tiko');
  });

  test('hook bundle tanpa target ditolak validasi (dilewati runtime)',
      () async {
    await File('${temp.path}/.tiko-plugin.yaml').writeAsString('''
name: pack
hooks:
  - event: session.titled
''');
    final bundle = PluginBundle.load(temp.path)!;
    expect(
      HookRuleConfig.validateJson(
        Map<String, dynamic>.from(bundle.hooks.first),
      ),
      isNotEmpty,
    );
  });

  test('hook bundle dengan path escape ditolak validasi', () async {
    await File('${temp.path}/.tiko-plugin.yaml').writeAsString('''
name: pack
hooks:
  - event: session.titled
    script: ../../escape.sh
''');
    final bundle = PluginBundle.load(temp.path)!;
    expect(
      HookRuleConfig.validateJson(
        Map<String, dynamic>.from(bundle.hooks.first),
      ),
      isNotEmpty,
    );
  });

  test('mcp bundle mempertahankan struktur map generik', () async {
    await File('${temp.path}/.tiko-plugin.yaml').writeAsString('''
name: pack
mcp:
  - id: bundle-files
    type: stdio
    command: ./server.sh
    allow: ["*"]
''');
    final bundle = PluginBundle.load(temp.path)!;
    expect(bundle.mcp.single['id'], 'bundle-files');
    expect(bundle.mcp.single['type'], 'stdio');
    expect((bundle.mcp.single['allow'] as List).single, '*');
  });
}
