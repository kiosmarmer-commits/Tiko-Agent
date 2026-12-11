import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

ProcessResult _pr({int exitCode = 0, String out = 'ok', String err = ''}) =>
    ProcessResult(0, exitCode, out, err);

void main() {
  ToolContext ctx() => ToolContext(
        session: Session(id: 's1', channel: 'cli', userKey: 'local'),
        workspacePath: '.',
      );

  test('forged tool terpersist ke katalog dan dipulihkan lintas forge', () async {
    final dir = await Directory.systemTemp.createTemp('tiko_forge_');
    final path = '${dir.path}/forged_tools.json';
    addTearDown(() => dir.delete(recursive: true));

    Future<ProcessResult> runner(List<String> parts) async =>
        _pr(out: 'halo dunia');

    // Forge #1: buat tool lewat tool_forge, kontrak lulus → katalog tersimpan.
    final forge1 = ToolForge(persistPath: path, commandRunner: runner);
    final tool1 = ToolForgeTool(
      forge: forge1,
      hasTool: (_) => false,
      registerTool: (_) {},
    );
    final res = await tool1.run({
      'name': 'greeter',
      'description': 'tool sapaan',
      'command': 'echo halo',
      'tests': [
        {'input': {}, 'expect_contains': 'halo'},
      ],
    }, ctx());
    expect(res.isError, isFalse, reason: res.content);
    expect(File(path).existsSync(), isTrue);
    expect(forge1.isInstalled('greeter'), isTrue);

    // Forge #2 (proses baru): pulihkan dari katalog — kontrak diuji ulang.
    final registered = <String>[];
    final forge2 = ToolForge(persistPath: path, commandRunner: runner);
    final summary = await forge2.restoreInstalled(
      hasTool: (name) => registered.contains(name),
      registerTool: (t) => registered.add(t.spec.name),
    );
    expect(summary.restored, 1);
    expect(registered, ['greeter']);
    expect(forge2.isInstalled('greeter'), isTrue);
  });

  test('restore fail-closed: kontrak tidak lulus lagi = tidak dipasang', () async {
    final dir = await Directory.systemTemp.createTemp('tiko_forge_');
    final path = '${dir.path}/forged_tools.json';
    addTearDown(() => dir.delete(recursive: true));

    // Forge #1 lulus (runner ok), forge #2 pakai runner yang gagal.
    final forge1 = ToolForge(
      persistPath: path,
      commandRunner: (parts) async => _pr(),
    );
    forge1.markInstalled(const ForgedToolDef(
      name: 'flaky',
      description: 'pernah lulus',
      command: ['run', 'flaky'],
      tests: [ForgeTest(input: {})],
    ));
    expect(File(path).existsSync(), isTrue);

    final forge2 = ToolForge(
      persistPath: path,
      commandRunner: (parts) async => _pr(exitCode: 1),
    );
    final summary = await forge2.restoreInstalled(
      hasTool: (_) => false,
      registerTool: (_) => fail('tidak boleh dipasang'),
    );
    expect(summary.restored, 0);
    expect(summary.skipped, isNotEmpty);
    expect(summary.skipped.first, contains('kontrak tidak lulus'));
  });

  test('forget menghapus dari katalog; entri invalid dilewati', () async {
    final dir = await Directory.systemTemp.createTemp('tiko_forge_');
    final path = '${dir.path}/forged_tools.json';
    addTearDown(() => dir.delete(recursive: true));

    final forge = ToolForge(
      persistPath: path,
      commandRunner: (parts) async => _pr(),
    );
    forge.markInstalled(const ForgedToolDef(
      name: 'doomed',
      description: 'akan dicabut',
      command: ['run', 'doomed'],
      tests: [ForgeTest(input: {})],
    ));
    forge.forget('doomed');
    expect(File(path).readAsStringSync(), contains('[]'));

    // Katalog berisi entri korup → restore mengabaikan dengan jujur.
    File(path).writeAsStringSync('[{"name": 42}]');
    final summary = await forge.restoreInstalled(
      hasTool: (_) => false,
      registerTool: (_) => fail('tidak boleh dipasang'),
    );
    expect(summary.restored, 0);
    expect(summary.skipped, isNotEmpty);
  });
}
