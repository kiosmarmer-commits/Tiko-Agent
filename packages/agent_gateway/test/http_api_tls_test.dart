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
    expect(jsonDecode(body)['error'], 'not_implemented');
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
    expect(jsonDecode(body)['error'], 'not_implemented');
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
}
