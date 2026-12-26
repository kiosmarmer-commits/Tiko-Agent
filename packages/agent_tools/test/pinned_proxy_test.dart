import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/src/pinned_proxy.dart';
import 'package:test/test.dart';

Future<String> ask(int port, String request) async {
  final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
  socket.write(request);
  final reply = await socket.cast<List<int>>().transform(utf8.decoder).join();
  socket.destroy();
  return reply;
}

void main() {
  test('tujuan yang resolve ke IP privat ditolak', () async {
    for (final ips in [
      ['127.0.0.1'],
      ['93.184.216.34', '10.0.0.5'],
      ['169.254.169.254'],
    ]) {
      final proxy = PinnedProxy(
        resolver: (_) async => ips.map(InternetAddress.new).toList(),
      );
      final port = await proxy.start();
      final reply = await ask(
        port,
        'CONNECT evil.example:443 HTTP/1.1\r\n\r\n',
      );
      expect(reply, startsWith('HTTP/1.1 403'), reason: '$ips');
      await proxy.close();
    }
  });

  test('meneruskan ke IP hasil satu kali resolve', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.write('ok:${request.uri}');
      await request.response.close();
    });
    var lookups = 0;
    final proxy = PinnedProxy(
      resolver: (_) async {
        lookups++;
        return [InternetAddress.loopbackIPv4];
      },
      isBlocked: (_) => false,
    );
    final port = await proxy.start();
    final reply = await ask(
      port,
      'GET http://site.example:${server.port}/x?a=1 HTTP/1.1\r\n'
      'Host: site.example\r\n\r\n',
    );
    expect(reply, contains('ok:/x?a=1'));
    expect(lookups, 1);
    await proxy.close();
    await server.close(force: true);
  });
}
