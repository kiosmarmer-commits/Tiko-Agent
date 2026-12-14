// Test XAA leg-2 (docs/70): tukar ID-JAG → access token di resource AS
// (grant_type urn:ietf:params:oauth:grant-type:id-jag + RFC 8707
// resource). Mock http.Client — deterministik tanpa jaringan.

import 'dart:convert';

import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

http.Response _json(Object body, {int status = 200}) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

void main() {
  group('McpOAuthXaaConfig', () {
    test('URL non-https ditolak', () {
      expect(
        () => McpOAuthXaaConfig(
          tokenUrl: 'http://as.example/token',
          clientId: 'c',
          resource: 'https://mcp.example',
          idJag: 'jag',
        ),
        throwsArgumentError,
      );
      expect(
        () => McpOAuthXaaConfig(
          tokenUrl: 'https://as.example/token',
          clientId: 'c',
          resource: 'ftp://mcp.example',
          idJag: 'jag',
        ),
        throwsArgumentError,
      );
    });

    test('client_id wajib; auth_method post/basic wajib client_secret', () {
      expect(
        () => McpOAuthXaaConfig(
          tokenUrl: 'https://as.example/token',
          clientId: '',
          resource: 'https://mcp.example',
          idJag: 'jag',
        ),
        throwsArgumentError,
      );
      expect(
        () => McpOAuthXaaConfig(
          tokenUrl: 'https://as.example/token',
          clientId: 'c',
          resource: 'https://mcp.example',
          idJag: 'jag',
          authMethod: 'post',
        ),
        throwsArgumentError,
      );
    });
  });

  group('McpOAuthXaa.token()', () {
    test('leg-2: form berisi grant_type id-jag, assertion, resource',
        () async {
      final requests = <({String? auth, Map<String, String> form})>[];
      final client = MockClient((req) async {
        final form = Uri.splitQueryString(req.body);
        requests.add((auth: req.headers['authorization'], form: form));
        return _json({
          'access_token': 'at-xaa-1',
          'token_type': 'Bearer',
          'expires_in': 300,
        });
      });
      final source = McpOAuthXaa(
        McpOAuthXaaConfig(
          tokenUrl: 'https://as.example/token',
          clientId: 'tiko-app',
          resource: 'https://mcp.example/mcp',
          idJag: 'jag-jwt-token',
          scopes: const ['read', 'write'],
        ),
        client: client,
      );
      final token = await source.token();
      expect(token, 'at-xaa-1');
      expect(requests, hasLength(1));
      final req = requests.single;
      expect(req.form['grant_type'],
          'urn:ietf:params:oauth:grant-type:id-jag');
      expect(req.form['assertion'], 'jag-jwt-token');
      expect(req.form['client_id'], 'tiko-app');
      expect(req.form['resource'], 'https://mcp.example/mcp');
      expect(req.form['scope'], 'read write');
      expect(req.auth, isNull);
    });

    test('auth_method post/basic menentukan pengiriman secret', () async {
      final requests = <({String? auth, Map<String, String> form})>[];
      final client = MockClient((req) async {
        requests.add((
          auth: req.headers['authorization'],
          form: Uri.splitQueryString(req.body),
        ));
        return _json({'access_token': 'at-2', 'expires_in': 60});
      });
      await McpOAuthXaa(
        McpOAuthXaaConfig(
          tokenUrl: 'https://as.example/token',
          clientId: 'c',
          resource: 'https://mcp.example',
          idJag: 'j',
          authMethod: 'post',
          clientSecret: 'sekret',
        ),
        client: client,
      ).token();
      expect(requests.single.form['client_secret'], 'sekret');

      await McpOAuthXaa(
        McpOAuthXaaConfig(
          tokenUrl: 'https://as.example/token',
          clientId: 'c',
          resource: 'https://mcp.example',
          idJag: 'j',
          authMethod: 'basic',
          clientSecret: 'sekret',
        ),
        client: client,
      ).token();
      expect(requests.last.auth, startsWith('Basic '));
      expect(requests.last.form.containsKey('client_secret'), isFalse);
    });

    test('token di-cache sampai kadaluarsa; invalidate() memaksa ulang',
        () async {
      var calls = 0;
      final client = MockClient((req) async {
        calls += 1;
        return _json({'access_token': 'at-$calls', 'expires_in': 3600});
      });
      final source = McpOAuthXaa(
        McpOAuthXaaConfig(
          tokenUrl: 'https://as.example/token',
          clientId: 'c',
          resource: 'https://mcp.example',
          idJag: 'j',
        ),
        client: client,
      );
      expect(await source.token(), 'at-1');
      expect(await source.token(), 'at-1');
      expect(calls, 1);
      source.invalidate();
      expect(await source.token(), 'at-2');
      expect(calls, 2);
    });

    test('error OAuth (invalid_grant) dilempar dengan kode', () async {
      final client = MockClient((req) async => _json(
            {'error': 'invalid_grant', 'error_description': 'jag expired'},
            status: 400,
          ));
      final source = McpOAuthXaa(
        McpOAuthXaaConfig(
          tokenUrl: 'https://as.example/token',
          clientId: 'c',
          resource: 'https://mcp.example',
          idJag: 'j',
        ),
        client: client,
      );
      await expectLater(
        source.token(),
        throwsA(isA<McpOAuthXaaException>()
            .having((e) => e.code, 'code', 'invalid_grant')
            .having((e) => e.message, 'message', contains('jag expired'))),
      );
    });

    test('respons 200 tanpa access_token → error jelas', () async {
      final client = MockClient((req) async => _json({'token_type': 'Bearer'}));
      final source = McpOAuthXaa(
        McpOAuthXaaConfig(
          tokenUrl: 'https://as.example/token',
          clientId: 'c',
          resource: 'https://mcp.example',
          idJag: 'j',
        ),
        client: client,
      );
      await expectLater(
        source.token(),
        throwsA(isA<McpOAuthXaaException>()
            .having((e) => e.code, 'code', 'no_access_token')),
      );
    });
  });

  test('implements McpOAuthTokenSource', () {
    expect(
      McpOAuthXaa(
        McpOAuthXaaConfig(
          tokenUrl: 'https://as.example/token',
          clientId: 'c',
          resource: 'https://mcp.example',
          idJag: 'j',
        ),
      ),
      isA<McpOAuthTokenSource>(),
    );
  });

  test('step-up tidak didukung (fail-closed, grant non-interaktif)', () async {
    final oauth = McpOAuthXaa(
      McpOAuthXaaConfig(
        tokenUrl: 'https://as.example/token',
        clientId: 'c',
        resource: 'https://mcp.example',
        idJag: 'j',
      ),
    );
    expect(oauth.supportsStepUp, isFalse);
    expect(await oauth.stepUpScopes(['read']), isFalse);
  });
}
