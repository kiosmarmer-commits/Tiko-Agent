import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:test/test.dart';

/// Fixture HTTPS loopback (self-signed) yang menyajikan Client ID Metadata
/// Document dan token endpoint untuk menguji CIMD tanpa jaringan nyata.
class _CimdFixture {
  _CimdFixture(this.certPath, this.keyPath);

  final String certPath;
  final String keyPath;

  late HttpServer server;
  late String base;

  final metadataFetches = <int>[];
  final tokenRequests = <({String? auth, Map<String, String> form})>[];

  /// Pola dokumen metadata; diubah per-test untuk skenario gagal.
  Map<String, dynamic> Function(String clientIdUrl) metadataBody =
      (clientIdUrl) => {
            'client_id': clientIdUrl,
            'redirect_uris': ['http://127.0.0.1:19999/callback'],
            'token_endpoint_auth_method': 'none',
          };

  Future<void> start() async {
    final context = SecurityContext()
      ..useCertificateChain(certPath)
      ..usePrivateKey(keyPath);
    server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    base = 'https://127.0.0.1:${server.port}';
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      if (req.uri.path == '/client-metadata') {
        metadataFetches.add(1);
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode(metadataBody('$base/client-metadata')));
        await req.response.close();
        return;
      }
      if (req.uri.path == '/as/token') {
        tokenRequests.add((
          auth: req.headers.value('authorization'),
          form: Uri.splitQueryString(body),
        ));
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'access_token': 'at-${tokenRequests.length}',
          'refresh_token': 'rt-${tokenRequests.length}',
          'token_type': 'Bearer',
          'expires_in': 3600,
        }));
        await req.response.close();
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    });
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }

  Future<void> close() => server.close(force: true);

  /// Klien yang mempercayai sertifikat self-signed fixture.
  http.Client trustFixture() => IOClient(
        HttpClient()..badCertificateCallback = ((cert, host, port) => true),
      );
}

Future<(String, String)> _generateCert(String dir) async {
  final cert = '$dir/cimd-test-cert.pem';
  final key = '$dir/cimd-test-key.pem';
  final result = await Process.run('openssl', [
    'req',
    '-x509',
    '-newkey',
    'rsa:2048',
    '-keyout',
    key,
    '-out',
    cert,
    '-days',
    '2',
    '-nodes',
    '-subj',
    '/CN=127.0.0.1',
  ]);
  if (result.exitCode != 0) {
    throw StateError('openssl gagal: ${result.stderr}');
  }
  return (cert, key);
}

void main() {
  late Directory certDir;
  late String certPath;
  late String keyPath;

  setUpAll(() async {
    certDir = await Directory.systemTemp.createTemp('tiko-cimd-test');
    final paths = await _generateCert(certDir.path);
    certPath = paths.$1;
    keyPath = paths.$2;
  });

  tearDownAll(() async {
    await certDir.delete(recursive: true);
  });

  group('CIMD: konfigurasi', () {
    test('client_id URL HTTPS diterima, URL tidak aman ditolak', () {
      McpOAuthAuthorizationCodeConfig(
        serverUrl: 'http://127.0.0.1/mcp',
        clientId: 'https://provider.example/.well-known/oauth-client',
        redirectPort: 19999,
      );
      expect(
        () => McpOAuthAuthorizationCodeConfig(
          serverUrl: 'http://127.0.0.1/mcp',
          clientId:
              'https://provider.example/${'a' * 2100}',
          redirectPort: 19999,
        ),
        throwsArgumentError,
      );
      expect(
        () => McpOAuthAuthorizationCodeConfig(
          serverUrl: 'http://127.0.0.1/mcp',
          clientId: 'https://user@provider.example/client',
          redirectPort: 19999,
        ),
        throwsArgumentError,
      );
      expect(
        () => McpOAuthAuthorizationCodeConfig(
          serverUrl: 'http://127.0.0.1/mcp',
          clientId: 'https://provider.example/client#frag',
          redirectPort: 19999,
        ),
        throwsArgumentError,
      );
      // client_id biasa (bukan URL) tetap diterima sampai 128 karakter.
      McpOAuthAuthorizationCodeConfig(
        serverUrl: 'http://127.0.0.1/mcp',
        clientId: 'a' * 128,
        redirectPort: 19999,
      );
      expect(
        () => McpOAuthAuthorizationCodeConfig(
          serverUrl: 'http://127.0.0.1/mcp',
          clientId: 'a' * 129,
          redirectPort: 19999,
        ),
        throwsArgumentError,
      );
    });
  });

  group('CIMD: alur interaktif', () {
    late _CimdFixture fake;
    setUp(() async {
      fake = _CimdFixture(certPath, keyPath);
      await fake.start();
    });
    tearDown(() => fake.close());

    McpOAuthAuthorizationCode build() {
      McpOAuthAuthorizationCode? oauthUnderTest;
      final oauth = McpOAuthAuthorizationCode(
        McpOAuthAuthorizationCodeConfig(
          serverUrl: 'http://127.0.0.1:18888/mcp',
          authorizationUrl: '${fake.base}/as/authorize',
          tokenUrl: '${fake.base}/as/token',
          clientId: '${fake.base}/client-metadata',
          redirectPort: 19999,
          authMethod: 'auto',
          useDiscovery: false,
          usePkce: true,
        ),
        client: fake.trustFixture(),
        onAuthorizeUrl: (url) {
          final injected = url.replace(queryParameters: {
            ...url.queryParameters,
            'code': 'good-code',
          });
          Future<void>.microtask(
              () => oauthUnderTest!.completeCallback(injected));
        },
        openBrowser: false,
      );
      oauthUnderTest = oauth;
      return oauth;
    }

    test('metadata di-fetch, client_id URL dipakai, auth method dari dokumen',
        () async {
      final oauth = build();
      final token = await oauth.token();

      expect(token, 'at-1');
      expect(fake.metadataFetches, hasLength(1));
      expect(oauth.clientMetadata, isNotNull);
      expect(oauth.clientMetadata!['client_id'], '${fake.base}/client-metadata');

      final authorize = oauth.lastAuthorizeUrl!;
      expect(authorize.queryParameters['client_id'],
          '${fake.base}/client-metadata');

      expect(fake.tokenRequests, hasLength(1));
      final tokenReq = fake.tokenRequests.single;
      // token_endpoint_auth_method: 'none' di dokumen -> tanpa Basic auth.
      expect(tokenReq.auth, isNull);
      expect(tokenReq.form['client_id'], '${fake.base}/client-metadata');
    });

    test('metadata hanya di-fetch sekali antar pemanggilan token', () async {
      final oauth = build();
      await oauth.token();
      await oauth.token();
      expect(fake.metadataFetches, hasLength(1));
    });

    test('client_id di dokumen tidak cocok -> gagal fail-closed', () async {
      fake.metadataBody = (clientIdUrl) => {
            'client_id': 'https://other.example/client',
            'redirect_uris': ['http://127.0.0.1:19999/callback'],
          };
      final oauth = build();
      await expectLater(
        oauth.token(),
        throwsA(
          isA<McpOAuthFlowException>()
              .having((e) => e.code, 'code', 'cimd_failed'),
        ),
      );
      expect(fake.tokenRequests, isEmpty);
    });

    test('redirect_uris tanpa loopback -> gagal fail-closed', () async {
      fake.metadataBody = (clientIdUrl) => {
            'client_id': clientIdUrl,
            'redirect_uris': ['https://app.example/callback'],
          };
      final oauth = build();
      await expectLater(
        oauth.token(),
        throwsA(
          isA<McpOAuthFlowException>()
              .having((e) => e.code, 'code', 'cimd_failed'),
        ),
      );
    });

    test('metadata HTTP 404 -> gagal fail-closed', () async {
      // Arahkan config ke path yang tidak ada.
      McpOAuthAuthorizationCode? oauthUnderTest;
      final oauth = McpOAuthAuthorizationCode(
        McpOAuthAuthorizationCodeConfig(
          serverUrl: 'http://127.0.0.1:18888/mcp',
          authorizationUrl: '${fake.base}/as/authorize',
          tokenUrl: '${fake.base}/as/token',
          clientId: '${fake.base}/tidak-ada',
          redirectPort: 19999,
          useDiscovery: false,
        ),
        client: fake.trustFixture(),
        onAuthorizeUrl: (url) {
          final injected = url.replace(queryParameters: {
            ...url.queryParameters,
            'code': 'good-code',
          });
          Future<void>.microtask(
              () => oauthUnderTest!.completeCallback(injected));
        },
        openBrowser: false,
      );
      oauthUnderTest = oauth;
      await expectLater(
        oauth.token(),
        throwsA(
          isA<McpOAuthFlowException>()
              .having((e) => e.code, 'code', 'cimd_failed'),
        ),
      );
    });
  });
}
