// C2 (docs/40) — test proxy jaringan sandbox docker (`sandbox.network_proxy`).
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  group('SandboxRunner networkProxy (C2 docs/40)', () {
    test('dockerRunPersistentArgv tanpa proxy: --network none, tanpa -e', () {
      final argv = dockerRunPersistentArgv(
        container: 'c1',
        root: '/tmp/ws',
        image: 'python:3.13-alpine',
      );
      expect(argv, containsAll(['--network', 'none']));
      expect(argv, isNot(contains('HTTP_PROXY')));
      expect(argv, isNot(contains('bridge')));
    });

    test('dockerRunPersistentArgv dengan proxy: bridge + env key-only', () {
      final argv = dockerRunPersistentArgv(
        container: 'c1',
        root: '/tmp/ws',
        image: 'python:3.13-alpine',
        networkProxy: 'http://proxy.local:3128',
      );
      expect(argv, containsAll(['--network', 'bridge']));
      // Key-only: nilai proxy tidak boleh masuk argv (muncul di `ps`).
      expect(argv, containsAll(['-e', 'HTTP_PROXY']));
      expect(argv, containsAll(['-e', 'HTTPS_PROXY']));
      expect(argv, containsAll(['-e', 'NO_PROXY']));
      expect(argv.join(' '), isNot(contains('proxy.local')),
          reason: 'nilai proxy tidak boleh masuk argv');
    });

    test('SandboxRunner default networkProxy kosong (perilaku lama)', () {
      expect(SandboxRunner(kind: SandboxKind.none).networkProxy, '');
      expect(
        SandboxRunner(kind: SandboxKind.docker, networkProxy: 'socks5://h:1')
            .networkProxy,
        'socks5://h:1',
      );
    });
  });
}
