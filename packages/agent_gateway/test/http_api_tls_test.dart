// docs/82 — endpoint TLS gateway: `GET /v1/tls/ca` publik (pra-trust,
// PEM root saja), `POST /v1/tls/install-trust` auth + loopback-only.
// Listener HTTPS (bindSecure) tidak diuji di sini — butuh sertifikat nyata
// (lihat round-trip openssl di tiko_runtime/test/local_ca_test.dart);
// jalur non-TLS (provider null → 501) diuji fail-closed di server biasa.
import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

void main() {
  late HttpApiServer server;
  late HttpApiServer tlsServer;

  setUp(() async {
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      host: '127.0.0.1',
      port: 0,
    );
    await server.start();
    addTearDown(server.stop);

    tlsServer = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      host: '127.0.0.1',
      port: 0,
      caCertProvider: () async =>
          '-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n',
      tlsTrustInstaller: () async => {'ok': true, 'os': 'test'},
      mobileConfigProvider: () async =>
          '<?xml version="1.0"?><plist version="1.0">'
          '<string>com.apple.security.root</string></plist>',
    );
    await tlsServer.start();
    addTearDown(tlsServer.stop);
  });

  Future<(int, Map<String, dynamic>)> post(
    HttpApiServer target,
    String path, {
    Map<String, String> headers = const {},
  }) async {
    final client = HttpClient();
    try {
      final request = await client.openUrl(
        'POST',
        Uri.parse('http://127.0.0.1:${target.boundPort}$path'),
      );
      headers.forEach(request.headers.set);
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      return (
        response.statusCode,
        body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(body) as Map<String, dynamic>,
      );
    } finally {
      client.close();
    }
  }

  Future<(int, String)> get(
    HttpApiServer target,
    String path, {
    Map<String, String> headers = const {},
  }) async {
    final client = HttpClient();
    try {
      final request = await client.openUrl(
        'GET',
        Uri.parse('http://127.0.0.1:${target.boundPort}$path'),
      );
      headers.forEach(request.headers.set);
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      return (response.statusCode, body);
    } finally {
      client.close();
    }
  }

  test('GET /v1/tls/ca tanpa provider → 501 fail-closed', () async {
    final (status, body) = await get(server, '/v1/tls/ca');
    expect(status, 501);
    expect(jsonDecode(body)['code'], 'not_implemented');
  });

  test('GET /v1/tls/ca dengan provider → 200 PEM tanpa auth (pra-trust)',
      () async {
    final (status, body) = await get(tlsServer, '/v1/tls/ca');
    expect(status, 200);
    expect(body, contains('BEGIN CERTIFICATE'));
  });

  test('POST /v1/tls/install-trust tanpa auth → 401', () async {
    final (status, _) = await post(server, '/v1/tls/install-trust');
    expect(status, 401);
  });

  test('POST /v1/tls/install-trust tanpa provider → 501 fail-closed',
      () async {
    final (status, body) = await post(
      server,
      '/v1/tls/install-trust',
      headers: {'authorization': 'Bearer manager-token-0123456789abcdef'},
    );
    expect(status, 501);
    expect(body['code'], 'not_implemented');
  });

  test('POST /v1/tls/install-trust loopback + auth → hasil installer',
      () async {
    final (status, body) = await post(
      tlsServer,
      '/v1/tls/install-trust',
      headers: {'authorization': 'Bearer manager-token-0123456789abcdef'},
    );
    expect(status, 200);
    expect(body['ok'], isTrue);
  });

  test('tanpa securityContext: boundTlsPort 0 (listener HTTPS tidak ada)',
      () {
    expect(server.boundTlsPort, 0);
    expect(tlsServer.boundTlsPort, 0);
  });

  test('GET /v1/tls/status tanpa provider → 501; dengan auth → 200',
      () async {
    final (noProvider, _) = await get(server, '/v1/tls/status',
        headers: {'authorization': 'Bearer manager-token-0123456789abcdef'});
    expect(noProvider, 501);

    final withStatus = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      host: '127.0.0.1',
      port: 0,
      tlsStatusProvider: () async => {
            'enabled': true,
            'tls_port': 8443,
            'client_certs': true,
          },
    );
    await withStatus.start();
    addTearDown(withStatus.stop);
    final (status, body) = await get(withStatus, '/v1/tls/status',
        headers: {'authorization': 'Bearer manager-token-0123456789abcdef'});
    expect(status, 200);
    expect(jsonDecode(body)['enabled'], isTrue);
  });

  test('GET /v1/tls/status tanpa auth → 401', () async {
    final (status, _) = await get(tlsServer, '/v1/tls/status');
    expect(status, 401);
  });

  test('GET /v1/tls/mobileconfig publik → plist; tanpa provider → 501',
      () async {
    final (status, body) = await get(tlsServer, '/v1/tls/mobileconfig');
    expect(status, 200);
    expect(body, contains('<plist'));
    expect(body, contains('com.apple.security.root'));

    final (absent, _) = await get(server, '/v1/tls/mobileconfig');
    expect(absent, 501);
  });

  test('GET /v1/tls/clients tanpa lister → 501; dengan auth → daftar',
      () async {
    final (absent, _) = await get(server, '/v1/tls/clients',
        headers: {'authorization': 'Bearer manager-token-0123456789abcdef'});
    expect(absent, 501);

    final withLister = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      host: '127.0.0.1',
      port: 0,
      clientCertsLister: () async => [
        {'device_id': 'laptop', 'expired': false},
      ],
    );
    await withLister.start();
    addTearDown(withLister.stop);
    final (status, body) = await get(withLister, '/v1/tls/clients',
        headers: {'authorization': 'Bearer manager-token-0123456789abcdef'});
    expect(status, 200);
    expect((jsonDecode(body)['clients'] as List).length, 1);
  });

  test('POST /v1/tls/clients: 400 body rusak/tanpa device_id; 200 issuer',
      () async {
    final withIssuer = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      host: '127.0.0.1',
      port: 0,
      clientCertIssuer: (body) async =>
          {'ok': true, 'device_id': body['device_id'], 'p12_base64': 'QQ=='},
    );
    await withIssuer.start();
    addTearDown(withIssuer.stop);
    final (badBody, _) = await post(
      withIssuer,
      '/v1/tls/clients',
      headers: {'authorization': 'Bearer manager-token-0123456789abcdef'},
    );
    expect(badBody, 400);

    final client = HttpClient();
    try {
      Future<(int, Map<String, dynamic>)> send(String body) async {
        final request = await client.postUrl(Uri.parse(
            'http://127.0.0.1:${withIssuer.boundPort}/v1/tls/clients'));
        request.headers.set('authorization',
            'Bearer manager-token-0123456789abcdef');
        request.headers.contentType = ContentType.json;
        request.write(body);
        final response = await request.close();
        final decoded = jsonDecode(await response.transform(utf8.decoder).join())
            as Map<String, dynamic>;
        return (response.statusCode, decoded);
      }

      final (noId, _) = await send('{"password":"x"}');
      expect(noId, 400);

      final (ok, result) = await send('{"device_id":"laptop"}');
      expect(ok, 200);
      expect(result['device_id'], 'laptop');
      expect(result['p12_base64'], 'QQ==');
    } finally {
      client.close();
    }
  });

  // docs/84 — mobileconfig gabungan (root CA + identitas klien p12):
  // auth WAJIB, 501 bila provider off, 400 tanpa device_id, 502 StateError.
  test('POST /v1/tls/clients/mobileconfig: 501/401/400/502/200', () async {
    final (noProvider, noProviderBody) = await post(
      server,
      '/v1/tls/clients/mobileconfig',
      headers: {'authorization': 'Bearer manager-token-0123456789abcdef'},
    );
    expect(noProvider, 501);
    expect(noProviderBody['code'], 'not_implemented');

    final withProvider = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      host: '127.0.0.1',
      port: 0,
      clientMobileConfigProvider: (body) {
        if (body['boom'] == true) {
          throw StateError('issuance gagal');
        }
        return Future.value('<?xml version="1.0"?>'
            '<dict><string>com.apple.security.pkcs12</string></dict>');
      },
    );
    await withProvider.start();
    addTearDown(withProvider.stop);

    final client = HttpClient();
    try {
      Future<(int, String)> send(String body, {bool auth = true}) async {
        final request = await client.postUrl(Uri.parse(
            'http://127.0.0.1:${withProvider.boundPort}'
            '/v1/tls/clients/mobileconfig'));
        if (auth) {
          request.headers.set(
              'authorization', 'Bearer manager-token-0123456789abcdef');
        }
        request.headers.contentType = ContentType.json;
        request.write(body);
        final response = await request.close();
        return (
          response.statusCode,
          await response.transform(utf8.decoder).join(),
        );
      }

      final (unauthorized, _) = await send('{"device_id":"laptop"}',
          auth: false);
      expect(unauthorized, 401);

      final (noId, _) = await send('{}');
      expect(noId, 400);

      final (boom, boomBody) = await send('{"device_id":"laptop","boom":true}');
      expect(boom, 502);
      expect(jsonDecode(boomBody)['code'], 'upstream_error');

      final (ok, okBody) = await send('{"device_id":"laptop"}');
      expect(ok, 200);
      expect(okBody, contains('com.apple.security.pkcs12'));
    } finally {
      client.close();
    }
  });

  // docs/84 — device auth proof-of-possession: challenge publik, auth
  // mengembalikan sesi tiko_devsession_* yang berlaku sebagai Bearer.
  test('POST /v1/device/challenge: 501 tanpa provider; 200 + 400', () async {
    final (absent, absentBody) = await post(server, '/v1/device/challenge');
    expect(absent, 501);
    expect(absentBody['code'], 'not_implemented');

    final withIssuer = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      host: '127.0.0.1',
      port: 0,
      deviceChallengeIssuer: (deviceId) => {
        'device_id': deviceId,
        'nonce': 'nonce-$deviceId',
        'expires_at': '2030-01-01T00:00:00Z',
      },
    );
    await withIssuer.start();
    addTearDown(withIssuer.stop);

    final client = HttpClient();
    try {
      Future<(int, Map<String, dynamic>)> send(
        String path,
        String body,
      ) async {
        final request = await client.postUrl(
            Uri.parse('http://127.0.0.1:${withIssuer.boundPort}$path'));
        request.headers.contentType = ContentType.json;
        request.write(body);
        final response = await request.close();
        return (
          response.statusCode,
          jsonDecode(await response.transform(utf8.decoder).join())
              as Map<String, dynamic>,
        );
      }

      final (noId, _) = await send('/v1/device/challenge', '{}');
      expect(noId, 400);

      final (ok, challenge) =
          await send('/v1/device/challenge', '{"device_id":"laptop"}');
      expect(ok, 200);
      expect(challenge['nonce'], 'nonce-laptop');
    } finally {
      client.close();
    }
  });

  test('POST /v1/device/auth: 501/401/200; sesi devsession dipakai _auth',
      () async {
    final withVerifier = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      host: '127.0.0.1',
      port: 0,
      deviceAuthVerifier: (deviceId, nonce, signature) async =>
          signature == 'valid-signature',
      tlsStatusProvider: () async => {'enabled': true},
    );
    await withVerifier.start();
    addTearDown(withVerifier.stop);

    final (absent, absentBody) = await post(server, '/v1/device/auth');
    expect(absent, 501);
    expect(absentBody['code'], 'not_implemented');

    final client = HttpClient();
    try {
      Future<(int, Map<String, dynamic>)> send(
        String body,
        Map<String, String> headers,
      ) async {
        final request = await client.postUrl(
            Uri.parse('http://127.0.0.1:${withVerifier.boundPort}'
                '/v1/device/auth'));
        headers.forEach(request.headers.set);
        request.headers.contentType = ContentType.json;
        request.write(body);
        final response = await request.close();
        return (
          response.statusCode,
          jsonDecode(await response.transform(utf8.decoder).join())
              as Map<String, dynamic>,
        );
      }

      Future<(int, String)> getStatus(String bearer) async {
        final request = await client.openUrl(
          'GET',
          Uri.parse(
              'http://127.0.0.1:${withVerifier.boundPort}/v1/tls/status'),
        );
        if (bearer.isNotEmpty) {
          request.headers.set('authorization', 'Bearer $bearer');
        }
        final response = await request.close();
        return (response.statusCode,
            await response.transform(utf8.decoder).join());
      }

      final (badProof, _) = await send(
        '{"device_id":"laptop","nonce":"n","signature":"salah"}',
        {},
      );
      expect(badProof, 401);
      final (missingFields, _) = await send('{"device_id":"laptop"}', {});
      expect(missingFields, 400);

      final (ok, session) = await send(
        '{"device_id":"laptop","nonce":"n","signature":"valid-signature"}',
        {},
      );
      expect(ok, 200);
      expect(session['token_type'], 'device_session');
      final token = session['token'] as String;
      expect(token, startsWith('tiko_devsession_'));

      // Faktor ketiga di _auth: sesi devsession lolos endpoint ber-auth,
      // token acak ditolak.
      expect((await getStatus(token)).$1, 200);
      expect((await getStatus('tiko_devsession_palsu')).$1, 401);
      expect((await getStatus('')).$1, 401);
    } finally {
      client.close();
    }
  });
}
