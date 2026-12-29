import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

Future<bool> _opensslAvailable() async {
  try {
    final result = await Process.run('openssl', const <String>['version']);
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
}

void main() {
  test('cookie LAN hanya diterbitkan melalui HTTPS dengan Secure', () async {
    if (!await _opensslAvailable()) return;
    final tmp = Directory.systemTemp.createTempSync('tiko-secure-cookie-');
    final webRoot = Directory('${tmp.path}/web')..createSync();
    File('${webRoot.path}/index.html').writeAsStringSync('<html>tiko</html>');
    final ca = LocalCaManager(
      caDir: tmp.path,
      hostname: 'localhost',
      extraDnsNames: const <String>['tiko.local'],
      ipAddresses: const <String>['127.0.0.1'],
    );
    expect(await ca.ensure(), isNull);

    Future<int> freePort() async {
      final probe = await HttpServer.bind('127.0.0.1', 0);
      final port = probe.port;
      await probe.close();
      return port;
    }

    final plainPort = await freePort();
    final tlsPort = await freePort();
    final server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      host: '0.0.0.0',
      port: plainPort,
      allowedHosts: const <String>['tiko.local'],
      uiCookieLan: true,
      webRoot: webRoot.path,
      securityContext: ca.buildSecurityContext(),
      tlsPort: tlsPort,
    );
    addTearDown(() async {
      await server.stop();
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    await server.start();

    Future<(int, String?)> get(String scheme, int port) async {
      final client = HttpClient()
        ..badCertificateCallback = (cert, host, port) => true;
      try {
        final request = await client.openUrl(
          'GET',
          Uri.parse('$scheme://127.0.0.1:$port/'),
        );
        request.headers.set('host', 'tiko.local');
        final response = await request.close();
        final status = response.statusCode;
        final cookie = response.headers.value('set-cookie');
        await response.drain<void>();
        return (status, cookie);
      } finally {
        client.close(force: true);
      }
    }

    final plain = await get('http', plainPort);
    expect(plain.$1, 200);
    expect(plain.$2, isNull);

    final secure = await get('https', tlsPort);
    expect(secure.$1, 200);
    expect(secure.$2, contains('tiko_web_session='));
    expect(secure.$2, contains('Secure'));
    expect(secure.$2, contains('HttpOnly'));
    expect(secure.$2, contains('SameSite=Strict'));
  });
}
