import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// G4 (docs/39) — discovery UDP opt-in: responder menjawab probe magic
/// TEPAT dengan JSON non-sensitif; client broadcast loopback menemukannya.
void main() {
  // Port tinggi khusus test (hindari bentrok dengan 47819 default).
  const port = 47851;

  late DiscoveryResponder responder;

  setUp(() async {
    responder = DiscoveryResponder(
      port: port,
      instanceName: 'tiko-test',
      version: '0.0.0-test',
      apiPort: 18999,
    );
    await responder.start();
  });

  tearDown(() async {
    await responder.stop();
  });

  test('client menemukan instance via broadcast loopback', () async {
    final client = DiscoveryClient(port: port);
    final found = await client.find();
    expect(found, hasLength(1));
    expect(found.first.name, 'tiko-test');
    expect(found.first.apiPort, 18999);
    expect(found.first.version, '0.0.0-test');
    expect(found.first.toString(), contains(':18999'));
  });

  test('probe asing diabaikan (magic tidak cocok -> tanpa reply)', () async {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      0,
      reuseAddress: true,
    );
    try {
      socket.send(
        utf8.encode('TIKO-DISCOVER-WRONG'),
        InternetAddress.loopbackIPv4,
        port,
      );
      // Beri waktu responder; tidak boleh ada datagram balasan.
      var gotReply = false;
      final deadline = DateTime.now().add(const Duration(milliseconds: 400));
      while (DateTime.now().isBefore(deadline)) {
        final datagram = socket.receive();
        if (datagram != null) {
          gotReply = true;
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
      expect(gotReply, isFalse, reason: 'probe asing tidak boleh dijawab');
    } finally {
      socket.close();
    }
  });

  test('responder kedua di port sama dapat start (fallback reusePort)',
      () async {
    final second = DiscoveryResponder(
      port: port,
      instanceName: 'tiko-second',
      version: '0.0.0-test',
      apiPort: 19000,
    );
    try {
      await second.start();
      expect(second.running, isTrue);
    } finally {
      await second.stop();
    }
  });
}
