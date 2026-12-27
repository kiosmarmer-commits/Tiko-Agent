import 'dart:async';
import 'dart:io';

import 'package:agent_tools/src/archive_external.dart';
import 'package:agent_tools/src/cdp_browser.dart';
import 'package:agent_tools/src/process_registry.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('tool_p2'));
  tearDown(() => dir.delete(recursive: true));

  test('proses dimatikan saat tenggat', () async {
    await expectLater(
      runArchiveProcess(
        'sleep',
        ['30'],
        timeout: const Duration(seconds: 1),
      ),
      throwsA(isA<TimeoutException>()),
    );
  }, testOn: 'linux');

  test('proses dimatikan saat kuota terlampaui', () async {
    await expectLater(
      runArchiveProcess(
        'sh',
        ['-c', 'head -c 100000 /dev/zero > ${dir.path}/f; exec sleep 30'],
        timeout: const Duration(seconds: 10),
        watchDir: dir.path,
        maxBytes: 1000,
      ),
      throwsA(isA<FileSystemException>()),
    );
  }, testOn: 'linux');

  test('staging berisi symlink ditolak', () {
    final source = Directory('${dir.path}/src')..createSync();
    Link('${source.path}/l').createSync('/etc');
    expect(promoteStaging(source.path, '${dir.path}/out'), isNotNull);
  }, testOn: 'linux');

  test('pid dengan perintah berbeda tidak cocok', () {
    expect(processCommandMatches(pid, 'bukan-perintah-ini'), isFalse);
  });

  test('endpoint CDP', () {
    expect(isSafeCdpEndpoint('ws://127.0.0.1:9222/devtools'), isTrue);
    expect(isSafeCdpEndpoint('wss://browser.example/devtools'), isTrue);
    expect(isSafeCdpEndpoint('ws://10.0.0.5:9222/devtools'), isFalse);
    expect(isSafeCdpEndpoint('http://127.0.0.1'), isFalse);
  });
}
