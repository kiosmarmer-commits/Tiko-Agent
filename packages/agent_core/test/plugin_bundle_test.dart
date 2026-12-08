import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

/// F4 (docs/36) — PluginBundle: manifest `.tiko-plugin.yaml` untuk paket
/// plugin workspace (skill + hook + referensi MCP).
void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('plugin-bundle-');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  test('manifest lengkap ter-parse: name/version/skills/hooks/mcp', () async {
    await File('${temp.path}/.tiko-plugin.yaml').writeAsString('''
name: research-pack
version: 1.2.0
skills:
  - skills/deep-research
  - skills/citation
hooks:
  - event: session.titled
    script: hooks/notify.sh
    timeout_sec: 20
mcp:
  - id: bundle-files
    type: stdio
    command: ./server.sh
    args: ["--root", "data"]
    allow: ["*"]
''');
    final bundle = PluginBundle.load(temp.path);
    expect(bundle, isNotNull);
    expect(bundle!.name, 'research-pack');
    expect(bundle.version, '1.2.0');
    expect(bundle.skills, ['skills/deep-research', 'skills/citation']);
    expect(bundle.hooks, hasLength(1));
    expect(bundle.hooks.first['event'], 'session.titled');
    expect(bundle.hooks.first['script'], 'hooks/notify.sh');
    expect(bundle.hooks.first['timeout_sec'], 20);
    expect(bundle.mcp, hasLength(1));
    expect(bundle.mcp.first['id'], 'bundle-files');
    expect((bundle.mcp.first['args'] as List).first, '--root');
  });

  test('tanpa manifest → null; manifest non-mapping → null', () async {
    expect(PluginBundle.load(temp.path), isNull);
    await File('${temp.path}/.tiko-plugin.yaml')
        .writeAsString('- hanya\n- daftar\n');
    expect(PluginBundle.load(temp.path), isNull);
  });

  test('name wajib string non-kosong → FormatException', () async {
    await File('${temp.path}/.tiko-plugin.yaml')
        .writeAsString('version: 1.0.0\n');
    expect(() => PluginBundle.load(temp.path), throwsFormatException);
  });

  test('YAML invalid → FormatException (pemanggil wajib menangkap)',
      () async {
    await File('${temp.path}/.tiko-plugin.yaml')
        .writeAsString('name: [tidak: valid');
    expect(() => PluginBundle.load(temp.path), throwsFormatException);
  });

  test('field opsional absent → daftar kosong', () async {
    await File('${temp.path}/.tiko-plugin.yaml')
        .writeAsString('name: minimal-pack\n');
    final bundle = PluginBundle.load(temp.path);
    expect(bundle, isNotNull);
    expect(bundle!.version, isNull);
    expect(bundle.skills, isEmpty);
    expect(bundle.hooks, isEmpty);
    expect(bundle.mcp, isEmpty);
  });
}
