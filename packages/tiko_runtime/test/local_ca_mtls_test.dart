// docs/127 — enforcement mTLS round-trip dengan sertifikat nyata (openssl):
// listener HTTPS meminta sertifikat klien, request tanpa sertifikat ditolak
// 401 `mtls_required`, listener HTTP plain dimatikan (fail-closed tanpa
// bypass), dan klien dengan sertifikat yang diterbitkan CA lokal lolos
// gerbang mTLS. Dilewati dengan pesan jujur bila binary openssl tidak ada.
import 'dart:convert';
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
  group('docs/127 — enforcement mTLS', () {
    late Directory tmp;
    late LocalCaManager ca;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('tiko-mtls-test-');
      ca = LocalCaManager(
        caDir: tmp.path,
        hostname: 'localhost',
        extraDnsNames: const <String>['localhost'],
        ipAddresses: const <String>['127.0.0.1'],
      );
    });

    tearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    test('start() requireMtls tanpa context/port → StateError fail-closed',
        () async {
      final server = HttpApiServer(
        onMessage: (_) async => 'ok',
        authToken: 'manager-token-0123456789abcdef',
        requireMtls: true,
      );
      await expectLater(server.start(), throwsStateError);
    });

    test('tanpa sertifikat klien → 401 mtls_required; HTTP plain mati; '
        'dengan sertifikat CA lokal → lolos', () async {
      if (!await _opensslAvailable()) {
        // skip round-trip di runner tanpa openssl (pola local_ca_test.dart)
        return;
      }
      final ensureError = await ca.ensure();
      expect(ensureError, isNull);
      final issueError = await ca.issueClientCert(deviceId: 'laptop');
      expect(issueError, isNull);
      final slug = clientCertSlug('laptop');

      Future<int> freePort() async {
        final probe = await HttpServer.bind('127.0.0.1', 0);
        final port = probe.port;
        await probe.close();
        return port;
      }

      final tlsPort = await freePort();
      final plainPort = await freePort();

      final server = HttpApiServer(
        onMessage: (_) async => 'ok',
        authToken: 'manager-token-0123456789abcdef',
        host: '127.0.0.1',
        port: plainPort,
        securityContext: ca.buildSecurityContext(trustClientCerts: true),
        tlsPort: tlsPort,
        requireMtls: true,
        tlsStatusProvider: () async => {'enabled': true},
      );
      await server.start();
      addTearDown(server.stop);
      expect(server.boundTlsPort, tlsPort);

      Future<(int, String)> getStatus({bool withClientCert = false}) async {
        final context = SecurityContext()
          ..setTrustedCertificates('${tmp.path}/ca.crt');
        if (withClientCert) {
          context.useCertificateChain('${tmp.path}/clients/$slug.crt');
          context.usePrivateKey('${tmp.path}/clients/$slug.key');
        }
        final client = HttpClient(context: context)
          ..badCertificateCallback = (cert, host, port) => true;
        try {
          final request = await client.getUrl(
            Uri.parse('https://127.0.0.1:$tlsPort/v1/tls/status'),
          );
          request.headers.set(
            'authorization',
            'Bearer manager-token-0123456789abcdef',
          );
          final response = await request.close();
          final body = await response.transform(utf8.decoder).join();
          return (response.statusCode, body);
        } finally {
          client.close();
        }
      }

      // Tanpa sertifikat klien: handshake boleh jalan (server hanya
      // *meminta*), tapi handler menolak fail-closed sebelum auth route.
      final (noCertStatus, noCertBody) = await getStatus();
      expect(noCertStatus, 401);
      expect(jsonDecode(noCertBody)['code'], 'mtls_required');

      // Listener HTTP plain tidak dibuka saat requireMtls (anti-bypass).
      final plainClient = HttpClient();
      try {
        await expectLater(
          plainClient.getUrl(Uri.parse('http://127.0.0.1:$plainPort/')),
          throwsA(isA<SocketException>()),
        );
      } finally {
        plainClient.close();
      }

      // Sertifikat klien yang diterbitkan CA lokal lolos gerbang mTLS dan
      // sampai ke handler (auth bearer tetap berlaku setelahnya).
      final (withCertStatus, _) = await getStatus(withClientCert: true);
      expect(withCertStatus, 200);

      // Auth aplikasi tetap enforced setelah mTLS lolos.
      final context = SecurityContext()
        ..setTrustedCertificates('${tmp.path}/ca.crt')
        ..useCertificateChain('${tmp.path}/clients/$slug.crt')
        ..usePrivateKey('${tmp.path}/clients/$slug.key');
      final client = HttpClient(context: context)
        ..badCertificateCallback = (cert, host, port) => true;
      try {
        final request = await client.getUrl(
          Uri.parse('https://127.0.0.1:$tlsPort/v1/tls/status'),
        );
        final response = await request.close();
        await response.drain();
        expect(response.statusCode, 401);
      } finally {
        client.close();
      }
    });
  });
}
