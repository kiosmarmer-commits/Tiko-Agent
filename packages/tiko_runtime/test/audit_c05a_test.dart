import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

ToolCall shell(Map<String, dynamic> args) =>
    ToolCall(id: '1', name: 'shell', args: args);

void main() {
  test('approval shell tidak bisa dibajak lewat command/cmd', () async {
    final dir = await Directory.systemTemp.createTemp('c05a');
    addTearDown(() => dir.delete(recursive: true));
    final rules = ApprovalRules(persistPath: '${dir.path}/r.json');
    await rules.remember(shell({'cmd': 'ls'}), scope: 'workspace');

    expect(rules.matches(shell({'cmd': 'ls -la'})), isTrue);
    expect(rules.matches(shell({'cmd': 'lsblk'})), isFalse);
    expect(rules.matches(shell({'command': 'ls', 'cmd': 'rm -rf .'})), isFalse);
  });

  test('aturan shell tanpa perintah tidak disimpan', () async {
    final dir = await Directory.systemTemp.createTemp('c05a');
    addTearDown(() => dir.delete(recursive: true));
    final rules = ApprovalRules(persistPath: '${dir.path}/r.json');
    await rules.remember(shell({}), scope: 'workspace');

    expect(rules.list(), isEmpty);
  });

  test('aturan prefix tidak meloloskan perintah berantai', () async {
    final dir = await Directory.systemTemp.createTemp('c05a');
    addTearDown(() => dir.delete(recursive: true));
    final rules = ApprovalRules(persistPath: '${dir.path}/r.json');
    await rules.remember(shell({'cmd': 'git status'}), scope: 'workspace');

    expect(rules.matches(shell({'cmd': 'git status -s'})), isTrue);
    for (final cmd in [
      'git status && rm -rf .',
      'git status ; id',
      'git status | sh',
      r'git status $(id)',
      'git status `id`',
      'git status > x',
      'git status \nrm x',
    ]) {
      expect(rules.matches(shell({'cmd': cmd})), isFalse, reason: cmd);
    }
  });
}
