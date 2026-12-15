// docs/81 — akses LAN via nama/IP: Host + Origin allowlist (opt-in
// `api.allowed_hosts`), IP interface sendiri saat bind non-loopback, dan
// gerbang cookie UI `ui_cookie_lan`. Fail-closed: tanpa config perilaku
// lama tidak berubah (host asing tetap 421).
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

class _FakeInterface implements NetworkInterface {
  @override
  List<InternetAddress> get addresses => [
        InternetAddress('192.168.1.10'),
        InternetAddress('127.0.0.1'),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late HttpApiServer server;
  late HttpApiServer loopbackServer;
  late Directory webRoot;

  Future<(int, HttpClientResponse)> getRaw(
    HttpApiServer target,
    String hostHeader,
    String path, {
    Map<String, String> headers = const {},
  }) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('http://127.0.0.1:${target.boundPort}$path');
      final request = await client.openUrl('GET', uri);
      request.headers.set('host', hostHeader);
      headers.forEach(request.headers.set);
      final response = await request.close();
      await response.drain<void>();
      return (response.statusCode, response);
    } finally {
      client.close();
    }
  }

  setUp(() async {
    webRoot = await Directory.systemTemp.createTemp('tiko_lan_web_');
    await File('${webRoot.path}/index.html')
        .writeAsString('<html>tiko</html>');
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      host: '0.0.0.0',
      port: 0,
      allowedHosts: const ['tiko.local'],
      webRoot: webRoot.path,
      ownAddressesProvider: () async => [_FakeInterface()],
    );
    await server.start();
    loopbackServer = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      host: '127.0.0.1',
      port: 0,
      webRoot: webRoot.path,
      ownAddressesProvider: () async => [_FakeInterface()],
    );
    await loopbackServer.start();
  });

  tearDown(() async {
    await server.stop();
    await loopbackServer.stop();
    await webRoot.delete(recursive: true);
  });

  test('Host tiko.local diterima bila ada di api.allowed_hosts (docs/81)',
      () async {
    final (status, _) = await getRaw(server, 'tiko.local:8787', '/health');
    expect(status, 200);
  });

  test('Host IP LAN milik mesin diterima saat bind non-loopback', () async {
    final (status, _) =
        await getRaw(server, '192.168.1.10:8787', '/health');
    expect(status, 200);
  });

  test('Host loopback tetap diterima', () async {
    final (status, _) = await getRaw(server, 'localhost:8787', '/health');
    expect(status, 200);
  });

  test('Host asing tetap 421 (anti DNS-rebinding tidak longgar)', () async {
    final (status, _) = await getRaw(server, 'evil.example:8787', '/health');
    expect(status, 421);
  });

  test('Tanpa config: tiko.local tetap 421 (fail-closed, default berubah?)',
      () async {
    final (status, _) =
        await getRaw(loopbackServer, 'tiko.local:8787', '/health');
    expect(status, 421);
  });

  test('cookie UI TIDAK diterbitkan di bind non-loopback tanpa gerbang',
      () async {
    final (status, res) = await getRaw(server, 'tiko.local:8787', '/');
    expect(status, 200);
    expect(res.headers.value('set-cookie'), isNull);
  });

  test('cookie UI diterbitkan bila uiCookieLan: true', () async {
    final lanServer = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      host: '0.0.0.0',
      port: 0,
      allowedHosts: const ['tiko.local'],
      uiCookieLan: true,
      webRoot: webRoot.path,
      ownAddressesProvider: () async => [_FakeInterface()],
    );
    await lanServer.start();
    addTearDown(lanServer.stop);
    final (status, res) = await getRaw(lanServer, 'tiko.local:8787', '/');
    expect(status, 200);
    expect(res.headers.value('set-cookie'), contains('tiko_web_session='));
  });

  test('cookie UI tetap diterbitkan di bind loopback (perilaku lama)',
      () async {
    final (status, res) = await getRaw(loopbackServer, 'localhost', '/');
    expect(status, 200);
    expect(res.headers.value('set-cookie'), contains('tiko_web_session='));
  });

  test('cookie dari tiko.local + Origin cocok → API lulus auth (501 provider '
      'null membuktikan bukan 401)', () async {
    final lanServer = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      host: '0.0.0.0',
      port: 0,
      allowedHosts: const ['tiko.local'],
      uiCookieLan: true,
      ownAddressesProvider: () async => [_FakeInterface()],
    );
    await lanServer.start();
    addTearDown(lanServer.stop);
    final (_, index) = await getRaw(lanServer, 'tiko.local:8787', '/');
    final cookie = index.headers.value('set-cookie')!;
    final value = cookie.split(';').first.trim();
    final (status, _) = await getRaw(
      lanServer,
      'tiko.local:8787',
      '/v1/insights',
      headers: {
        'cookie': value,
        'origin': 'http://tiko.local:8787',
      },
    );
    expect(status, 501);
  });

  test('cookie + Origin asing → 401 (Origin allowlist tetap fail-closed)',
      () async {
    final lanServer = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      host: '0.0.0.0',
      port: 0,
      allowedHosts: const ['tiko.local'],
      uiCookieLan: true,
      ownAddressesProvider: () async => [_FakeInterface()],
    );
    await lanServer.start();
    addTearDown(lanServer.stop);
    final (_, index) = await getRaw(lanServer, 'tiko.local:8787', '/');
    final cookie = index.headers.value('set-cookie')!.split(';').first.trim();
    final (status, _) = await getRaw(
      lanServer,
      'tiko.local:8787',
      '/v1/insights',
      headers: {
        'cookie': cookie,
        'origin': 'http://evil.example',
      },
    );
    expect(status, 401);
  });

  test('env-style multi host dinormalisasi (huruf besar + spora spasi)',
      () async {
    final multi = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      host: '0.0.0.0',
      port: 0,
      allowedHosts: const ['TIKO.Home.Arpa', ' ', 'dashboard.local'],
      ownAddressesProvider: () async => [_FakeInterface()],
    );
    await multi.start();
    addTearDown(multi.stop);
    final (ok, _) = await getRaw(multi, 'dashboard.local', '/health');
    expect(ok, 200);
    final (mixed, _) =
        await getRaw(multi, 'tiko.home.arpa:8787', '/health');
    expect(mixed, 200);
  });
}
