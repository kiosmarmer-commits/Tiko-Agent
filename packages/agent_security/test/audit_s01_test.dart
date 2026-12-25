import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_security/agent_security.dart';
import 'package:test/test.dart';

void main() {
  final session = Session(id: 's', channel: 'cli', userKey: 'u');

  test('command berbeda dari cmd ditolak di semua mode', () async {
    for (final mode in PermissionMode.values) {
      final gate = MatrixPermissionGate(mode: mode);
      final r = await gate.check(
        const ToolCall(
          id: '1',
          name: 'shell',
          args: {'command': 'ls', 'cmd': 'rm -rf .'},
        ),
        session,
      );
      expect(r.verdict, isNot(PermissionVerdict.allowed), reason: '$mode');
    }
  });

  test('opsi git berbahaya ditolak', () {
    final policy = ShellPolicy();
    for (final cmd in [
      'git diff --output=x',
      'git log --outp x',
      'git diff --ext-diff',
      'git diff --no-index a b',
    ]) {
      expect(policy.check(cmd), isNotNull, reason: cmd);
    }
    expect(policy.check('git diff --stat'), isNull);
  });

  test('header sensitif disunting', () {
    final out = SecretRedactor().redactMap({'x-api-key': 'abc', 'Cookie': 'd'});
    expect(out.values, everyElement('***REDACTED***'));
  });

  test('tulis secret bersamaan tidak hilang', () async {
    final dir = await Directory.systemTemp.createTemp('tss');
    addTearDown(() => dir.delete(recursive: true));
    final store = SecretStore(path: '${dir.path}/s.bin', passphrase: 'p');
    await Future.wait([store.write('a', '1'), store.write('b', '2')]);
    expect(await store.read('a'), '1');
    expect(await store.read('b'), '2');
  });
}
