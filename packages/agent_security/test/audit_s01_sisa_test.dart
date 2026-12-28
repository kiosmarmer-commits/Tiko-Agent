import 'dart:io';

import 'package:agent_security/src/prompt_guard.dart';
import 'package:agent_security/src/secret_store.dart';
import 'package:test/test.dart';

void main() {
  test('sanitize selalu memberi teks bersih', () {
    const text = 'buka p\u0430ypal sekarang';
    final verdict = const PromptGuard(
      blockThreshold: GuardSeverity.critical,
    ).inspectInput(text);
    expect(verdict.action, GuardAction.sanitize);
    expect(verdict.sanitizedText, contains('[REMOVED:PI-013]'));
  });

  test('delete tidak disalip write yang masih berjalan', () async {
    final dir = await Directory.systemTemp.createTemp('secret');
    addTearDown(() => dir.delete(recursive: true));
    final store = SecretStore(path: '${dir.path}/s', passphrase: 'rahasia-uji');
    final writing = store.write('k', 'v');
    final deleting = store.delete();
    await Future.wait([writing, deleting]);
    expect(await store.read('k'), isNull);
  });
}
