import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// Fake server RFC 8628: `/device` mengeluarkan device_code; `/token`
/// mem-poll sesuai skenario yang diantrekan test.
class _DeviceFixture {
  late final HttpServer server;
  late final String base;
  final deviceRequests = <Map<String, dynamic>>[];
  final tokenRequests = <Map<String, dynamic>>[];

  /// Respons polling berikutnya: 'pending' | 'slow_down' | 'granted' |
  /// 'expired' | 'denied'. Kosong = granted.
  final queue = <String>[];
  var grantedToken = 'dev-tok-1';

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      if (req.uri.path == '/device') {
        deviceRequests.add(Uri.splitQueryString(body));
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'device_code': 'dev-code-xyz',
          'user_code': 'WDVX-MRKT',
          'verification_uri': '$base/activate',
          'expires_in': 600,
          'interval': 1,
        }));
        await req.response.close();
        return;
      }
      if (req.uri.path == '/token') {
        tokenRequests.add(Uri.splitQueryString(body));
        final scenario = queue.isEmpty ? 'granted' : queue.removeAt(0);
        req.response.headers.contentType = ContentType.json;
        switch (scenario) {
          case 'pending':
            req.response.statusCode = 400;
            req.response.write(
              jsonEncode({'error': 'authorization_pending'}),
            );
          case 'slow_down':
            req.response.statusCode = 400;
            req.response.write(jsonEncode({'error': 'slow_down'}));
          case 'expired':
            req.response.statusCode = 400;
            req.response.write(jsonEncode({'error': 'expired_token'}));
          case 'denied':
            req.response.statusCode = 400;
            req.response.write(jsonEncode({'error': 'access_denied'}));
          default:
            req.response.write(jsonEncode({
              'access_token': grantedToken,
              'token_type': 'Bearer',
              'expires_in': 3600,
            }));
        }
        await req.response.close();
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    });
  }

  Future<void> close() async {
    await server.close(force: true);
  }
}

McpOAuthDeviceCode _source(
  _DeviceFixture fixture, {
  List<String> scopes = const [],
}) =>
    McpOAuthDeviceCode(
      McpOAuthDeviceCodeConfig(
        deviceAuthUrl: '${fixture.base}/device',
        tokenUrl: '${fixture.base}/token',
        clientId: 'tiko-cli',
        scopes: scopes,
      ),
      delayOverride: (_) async {},
    );

void main() {
  test('device code: pending -> granted menghasilkan token', () async {
    final fixture = _DeviceFixture()..queue.addAll(['pending', 'pending']);
    await fixture.start();
    addTearDown(fixture.close);

    final source = _source(fixture);
    expect(await source.token(), 'dev-tok-1');
    expect(fixture.deviceRequests.single['client_id'], 'tiko-cli');
    expect(fixture.tokenRequests.last['device_code'], 'dev-code-xyz');
    expect(
      fixture.tokenRequests.last['grant_type'],
      'urn:ietf:params:oauth:grant-type:device_code',
    );
    expect(source.userCode, 'WDVX-MRKT');
    expect(source.verificationUri, endsWith('/activate'));
    expect(source.fetchCount, 1);
  });

  test('device code: onAuthorizationRequired dipanggil dengan uri + kode',
      () async {
    final fixture = _DeviceFixture();
    await fixture.start();
    addTearDown(fixture.close);

    final instructions = <String>[];
    final source = _source(fixture)
      ..onAuthorizationRequired = (uri, code) {
        instructions.add('$uri $code');
      };
    expect(await source.token(), 'dev-tok-1');
    expect(instructions, hasLength(1));
    expect(instructions.single, endsWith('WDVX-MRKT'));
    expect(instructions.single, contains('/activate'));
  });

  test('device code: tanpa callback tetap sukses (kompatibel)', () async {
    final fixture = _DeviceFixture();
    await fixture.start();
    addTearDown(fixture.close);

    final source = _source(fixture);
    expect(await source.token(), 'dev-tok-1');
  });

  test('device code: slow_down diteruskan lalu granted', () async {
    final fixture = _DeviceFixture()..queue.addAll(['slow_down', 'pending']);
    await fixture.start();
    addTearDown(fixture.close);

    final source = _source(fixture);
    expect(await source.token(), 'dev-tok-1');
    expect(fixture.tokenRequests.length, 3);
  });

  test('device code: access_denied gagal permanen dengan kode', () async {
    final fixture = _DeviceFixture()..queue.add('denied');
    await fixture.start();
    addTearDown(fixture.close);

    final source = _source(fixture);
    await expectLater(
      source.token(),
      throwsA(isA<McpOAuthFlowException>().having(
        (e) => e.code,
        'code',
        'access_denied',
      )),
    );
  });

  test('device code: expired_token gagal permanen', () async {
    final fixture = _DeviceFixture()..queue.add('expired');
    await fixture.start();
    addTearDown(fixture.close);

    final source = _source(fixture);
    await expectLater(
      source.token(),
      throwsA(isA<McpOAuthFlowException>().having(
        (e) => e.code,
        'code',
        'expired_token',
      )),
    );
  });

  test('device code: token di-cache sampai invalidate', () async {
    final fixture = _DeviceFixture();
    await fixture.start();
    addTearDown(fixture.close);

    final source = _source(fixture);
    expect(await source.token(), 'dev-tok-1');
    expect(await source.token(), 'dev-tok-1');
    expect(source.fetchCount, 1);
    source.invalidate();
    expect(await source.token(), 'dev-tok-1');
    expect(source.fetchCount, 2);
  });

  test('device code: scope diteruskan ke device endpoint', () async {
    final fixture = _DeviceFixture();
    await fixture.start();
    addTearDown(fixture.close);

    final source = _source(fixture, scopes: ['repo', 'read:user']);
    expect(await source.token(), 'dev-tok-1');
    expect(fixture.deviceRequests.single['scope'], 'repo read:user');
  });

  test('config device code: URL/parameter tidak valid ditolak', () {
    expect(
      () => McpOAuthDeviceCodeConfig(
        deviceAuthUrl: 'ftp://example.com/device',
        tokenUrl: 'https://example.com/token',
        clientId: 'c',
      ),
      throwsArgumentError,
    );
    expect(
      () => McpOAuthDeviceCodeConfig(
        deviceAuthUrl: 'https://example.com/device',
        tokenUrl: 'https://example.com/token',
        clientId: '',
      ),
      throwsArgumentError,
    );
    expect(
      () => McpOAuthDeviceCodeConfig(
        deviceAuthUrl: 'https://example.com/device',
        tokenUrl: 'https://example.com/token',
        clientId: 'c',
        scopes: List.filled(33, 's'),
      ),
      throwsArgumentError,
    );
  });

  test('loader menerima oauth device_code bentuk emission tool_ops', () async {
    final registry = ToolRegistry();
    final loader = McpToolLoader(registry, sandbox: SandboxRunner());
    final loaded = await loader.loadServers([
      {
        'id': 'ghdev',
        'type': 'http',
        'url': 'https://mcp.githubcopilot.example.test/mcp',
        'allow': ['list_prs'],
        'risk': 'high',
        'oauth': {
          'grant_type': 'device_code',
          // Loopback port 9 = koneksi langsung ditolak: deterministik tanpa
          // jaringan. URL asli (github.com) membuat CI memanggil endpoint
          // device-code sungguhan lalu polling sampai test timeout.
          'device_auth_url': 'http://127.0.0.1:9/login/device/code',
          'token_url': 'http://127.0.0.1:9/login/oauth/access_token',
          'client_id': 'tiko-cli',
          'scopes': ['repo'],
        },
      },
    ]);
    expect(loaded, 0);
    expect(loader.statuses.single['status'], 'failed',
        reason: 'oauth valid; kegagalan hanya karena host tidak terjangkau: '
            '${loader.statuses.single['detail']}');
  });

  test('loader menolak oauth device_code tanpa device_auth_url', () async {
    final registry = ToolRegistry();
    final loader = McpToolLoader(registry, sandbox: SandboxRunner());
    await loader.loadServers([
      {
        'id': 'bad',
        'type': 'http',
        'url': 'https://mcp.example.test/mcp',
        'allow': ['t'],
        'risk': 'high',
        'oauth': {
          'grant_type': 'device_code',
          'token_url': 'https://example.test/token',
          'client_id': 'tiko-cli',
        },
      },
    ]);
    expect(loader.statuses.single['status'], 'invalid');
    expect(
      '${loader.statuses.single['detail']}',
      contains('device_auth_url'),
    );
  });
}
