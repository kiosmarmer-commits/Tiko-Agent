import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// Fake server gabungan (token endpoint + MCP endpoint) untuk menguji
/// step-up authorization (RFC 9728 §7.5) tanpa server nyata.
class _StepUpFixture {
  late HttpServer server;
  late String base;

  final tokenRequests = <Map<String, String>>[];
  final mcpRequests = <({String? auth, Map<String, dynamic> body})>[];
  var mcpInsufficientScope = false;

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      if (req.uri.path == '/token' || req.uri.path == '/as/token') {
        tokenRequests.add(Uri.splitQueryString(body));
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'access_token': 'tok-${tokenRequests.length}',
          'refresh_token': 'rt-${tokenRequests.length}',
          'token_type': 'Bearer',
          'expires_in': 3600,
        }));
        await req.response.close();
        return;
      }
      if (req.method == 'GET') {
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }
      final rpc = jsonDecode(body) as Map<String, dynamic>;
      mcpRequests.add((auth: req.headers.value('authorization'), body: rpc));
      req.response.headers.contentType = ContentType.json;
      if (mcpInsufficientScope && mcpRequests.length == 1) {
        req.response.statusCode = 403;
        req.response.headers.set(
          'WWW-Authenticate',
          'Bearer error="insufficient_scope", scope="repo"',
        );
        req.response.write(jsonEncode({'error': 'insufficient_scope'}));
        await req.response.close();
        return;
      }
      final id = rpc['id'];
      final method = rpc['method']?.toString() ?? '';
      req.response.write(jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'result': method == 'tools/list'
            ? {
                'tools': [
                  {
                    'name': 'stub_tool',
                    'description': 'stub',
                    'inputSchema': {'type': 'object'},
                  },
                ],
              }
            : {
                'protocolVersion': '2025-11-25',
                'serverInfo': {'name': 'stub', 'version': '1.0'},
              },
      }));
      await req.response.close();
    });
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }

  Future<void> close() => server.close(force: true);

  McpOAuthClientCredentials buildOauth({List<String> scopes = const ['mcp:read']}) =>
      McpOAuthClientCredentials(
        McpOAuthConfig(
          tokenUrl: '$base/token',
          clientId: 'tiko-client',
          clientSecret: 'tiko-secret',
          scopes: scopes,
        ),
      );
}

void main() {
  group('step-up: client_credentials', () {
    late _StepUpFixture fake;
    setUp(() async {
      fake = _StepUpFixture();
      await fake.start();
    });
    tearDown(() => fake.close());

    test('scope efektif digabung, token lama dibuang, request berikutnya '
        'memakai scope baru', () async {
      final oauth = fake.buildOauth();
      expect(oauth.supportsStepUp, isTrue);

      final first = await oauth.token();
      expect(first, 'tok-1');
      expect(fake.tokenRequests.single['scope'], 'mcp:read');

      final ok = await oauth.stepUpScopes(['repo']);
      expect(ok, isTrue);

      final second = await oauth.token();
      expect(second, 'tok-2');
      expect(fake.tokenRequests, hasLength(2));
      expect(fake.tokenRequests.last['scope'], 'mcp:read repo');
    });

    test('scope yang sudah ada tidak dianggap kenaikan', () async {
      final oauth = fake.buildOauth();
      await oauth.token();
      expect(await oauth.stepUpScopes(['mcp:read']), isTrue);
      await oauth.token();
      expect(fake.tokenRequests, hasLength(1));
    });

    test('gagal bila hasil merge melebihi 32 scope', () async {
      final oauth = fake.buildOauth();
      final many = List.generate(32, (i) => 's$i');
      expect(await oauth.stepUpScopes(many), isFalse);
      expect(await oauth.stepUpScopes(['  ']), isFalse);
    });
  });

  group('step-up: authorization_code', () {
    late _StepUpFixture fake;
    setUp(() async {
      fake = _StepUpFixture();
      await fake.start();
    });
    tearDown(() => fake.close());

    McpOAuthAuthorizationCode build() {
      McpOAuthAuthorizationCode? oauthUnderTest;
      final oauth = McpOAuthAuthorizationCode(
        McpOAuthAuthorizationCodeConfig(
          serverUrl: '${fake.base}/mcp',
          authorizationUrl: '${fake.base}/as/authorize',
          tokenUrl: '${fake.base}/as/token',
          clientId: 'conf-client',
          scopes: const ['mcp:read'],
          redirectPort: 19999,
          authMethod: 'none',
          useDiscovery: false,
          usePkce: true,
        ),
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

    test('step-up lalu refresh_token membawa scope gabungan', () async {
      final oauth = build();
      expect(oauth.supportsStepUp, isTrue);
      final first = await oauth.token();
      expect(first, 'tok-1');
      expect(fake.tokenRequests.single['grant_type'], 'authorization_code');
      // Pada grant authorization_code scope disampaikan lewat URL otorisasi.
      expect(oauth.lastAuthorizeUrl!.queryParameters['scope'], 'mcp:read');

      expect(await oauth.stepUpScopes(['extra']), isTrue);
      final second = await oauth.token();
      expect(second, 'tok-2');
      expect(fake.tokenRequests, hasLength(2));
      expect(fake.tokenRequests.last['grant_type'], 'refresh_token');
      expect(fake.tokenRequests.last['scope'], 'mcp:read extra');
    });
  });

  group('parseWwwAuthenticateScopes', () {
    test('header Bearer dengan scope berkutip', () {
      expect(
        HttpMcpClient.parseWwwAuthenticateScopes(
          'Bearer error="insufficient_scope", scope="repo read:user"',
        ),
        ['repo', 'read:user'],
      );
    });

    test('header tanpa tanda kutip', () {
      expect(
        HttpMcpClient.parseWwwAuthenticateScopes('Bearer scope=repo'),
        ['repo'],
      );
    });

    test('header kosong atau tanpa scope', () {
      expect(HttpMcpClient.parseWwwAuthenticateScopes(null), isEmpty);
      expect(HttpMcpClient.parseWwwAuthenticateScopes(''), isEmpty);
      expect(
        HttpMcpClient.parseWwwAuthenticateScopes('Bearer error="invalid_token"'),
        isEmpty,
      );
    });
  });

  group('step-up e2e: HttpMcpClient', () {
    late _StepUpFixture fake;
    setUp(() async {
      fake = _StepUpFixture();
      await fake.start();
    });
    tearDown(() => fake.close());

    test('403 insufficient_scope -> scope dinaikkan -> replay sukses',
        () async {
      fake.mcpInsufficientScope = true;
      final oauth = fake.buildOauth();
      final client = HttpMcpClient(baseUrl: fake.base, oauth: oauth);
      await client.start();

      expect(client.serverName, 'stub');
      // initialize (ditolak 403) + replay initialize + notification.
      expect(fake.mcpRequests, hasLength(3));
      expect(fake.mcpRequests[0].auth, 'Bearer tok-1');
      expect(fake.mcpRequests[1].auth, 'Bearer tok-2');
      expect(fake.tokenRequests, hasLength(2));
      expect(fake.tokenRequests.last['scope'], 'mcp:read repo');
      expect(
        client.transportErrors
            .any((e) => '$e'.contains('step-up')),
        isTrue,
      );
      await client.close();
    });
  });
}
