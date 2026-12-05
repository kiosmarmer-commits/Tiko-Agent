import 'dart:async';
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

void main() {
  late Session session;

  setUp(() {
    session = Session(id: 's', channel: 'cli', userKey: 'u');
  });

  ToolContext ctx() => ToolContext(
        session: session,
        workspacePath: '.',
      );

  OAuthConnectionConfig config({int port = 0}) => OAuthConnectionConfig(
        name: 'notion',
        authorizeUrl: 'https://auth.example.com/authorize',
        tokenUrl: 'https://auth.example.com/token',
        clientIdRef: 'env:NOTION_CLIENT_ID',
        scopes: const ['read'],
        redirectPort: port,
      );

  test('fromMap menolak non-HTTPS dan client_id tanpa env ref', () {
    expect(
      () => OAuthConnectionConfig.fromMap('x', {
        'authorize_url': 'http://insecure.com/a',
        'token_url': 'https://ok.com/t',
        'client_id': 'env:X',
      }),
      throwsArgumentError,
    );
    expect(
      () => OAuthConnectionConfig.fromMap('x', {
        'authorize_url': 'https://ok.com/a',
        'token_url': 'https://ok.com/t',
        'client_id': 'plaintext-id',
      }),
      throwsArgumentError,
    );
    final ok = OAuthConnectionConfig.fromMap('x', {
      'authorize_url': 'https://ok.com/a',
      'token_url': 'https://ok.com/t',
      'client_id': 'env:X',
      'scopes': ['a', 'b'],
    });
    expect(ok.name, 'x');
    expect(ok.scopes, ['a', 'b']);
    expect(ok.usePkce, isTrue);
  });

  test('oauth_connect fail-closed: tanpa config / tanpa sink / tanpa env',
      () async {
    final r1 = await OauthConnectTool(
      connections: const {},
      onToken: (_, __, ___, ____) async {},
    ).run({'connection': 'notion'}, ctx());
    expect(r1.isError, isTrue);
    expect(r1.content, contains('tidak dikonfigurasi'));

    final r2 = await OauthConnectTool(
      connections: {'notion': config()},
    ).run({'connection': 'notion'}, ctx());
    expect(r2.isError, isTrue);
    expect(r2.content, contains('token store'));

    final r3 = await OauthConnectTool(
      connections: {'notion': config()},
      env: const {},
      onToken: (_, __, ___, ____) async {},
    ).run({'connection': 'notion'}, ctx());
    expect(r3.isError, isTrue);
    expect(r3.content, contains('NOTION_CLIENT_ID'));
  });

  test('oauth_connect alur penuh: callback loopback -> token ke sink',
      () async {
    const port = 18923;
    final urlCompleter = Completer<String>();
    String? capturedBody;
    Map<String, String>? capturedHeaders;
    String? capturedToken;
    String? capturedRefresh;
    DateTime? capturedExpiry;
    String? capturedConnection;

    final tool = OauthConnectTool(
      connections: {'notion': config(port: port)},
      env: const {'NOTION_CLIENT_ID': 'client-123'},
      onToken: (connection, accessToken, refreshToken, expiresAt) async {
        capturedConnection = connection;
        capturedToken = accessToken;
        capturedRefresh = refreshToken;
        capturedExpiry = expiresAt;
      },
      onAuthorizeUrl: urlCompleter.complete,
      transport: (method, url, headers, body) async {
        capturedBody = body;
        capturedHeaders = headers;
        return http.Response(
          jsonEncode({
            'access_token': 'at-xyz',
            'refresh_token': 'rt-1',
            'expires_in': 3600,
          }),
          200,
        );
      },
    );

    final future = tool.run({'connection': 'notion'}, ctx());
    final authorizeUrl = Uri.parse(await urlCompleter.future);
    expect(authorizeUrl.queryParameters['redirect_uri'],
        'http://127.0.0.1:$port/callback');
    expect(authorizeUrl.queryParameters['code_challenge_method'], 'S256');
    expect(
      authorizeUrl.queryParameters['code_challenge'],
      isNot(equals('')),
    );

    final callback = await http.get(Uri.parse(
      'http://127.0.0.1:$port/callback?'
      'code=auth-code-1&state=${authorizeUrl.queryParameters['state']}',
    ));
    expect(callback.statusCode, 200);

    final r = await future;
    expect(r.isError, isFalse, reason: r.content);
    expect(capturedConnection, 'notion');
    expect(capturedToken, 'at-xyz');
    expect(capturedRefresh, 'rt-1');
    expect(capturedExpiry, isNotNull);
    expect(capturedBody, contains('grant_type=authorization_code'));
    expect(capturedBody, contains('code=auth-code-1'));
    expect(capturedHeaders!['Accept'], 'application/json');
    expect(r.content, contains('oauth:notion'));
    expect(r.content.contains('at-xyz'), isFalse);
  });

  test('oauth_connect menolak state callback yang tidak cocok', () async {
    const port = 18924;
    final urlCompleter = Completer<String>();
    final tool = OauthConnectTool(
      connections: {'svc': config(port: port)},
      env: const {'NOTION_CLIENT_ID': 'c'},
      onToken: (_, __, ___, ____) async {},
      onAuthorizeUrl: urlCompleter.complete,
      transport: (method, url, headers, body) async =>
          http.Response('{}', 200),
    );
    final future = tool.run({'connection': 'svc'}, ctx());
    await urlCompleter.future;
    await http.get(Uri.parse(
      'http://127.0.0.1:$port/callback?code=x&state=salah',
    ));
    final r = await future;
    expect(r.isError, isTrue);
    expect(r.content, contains('state'));
  });

  test('oauth_status menampilkan status tanpa nilai token', () async {
    final tool = OauthStatusTool(
      connections: {'notion': config()},
      tokenStatus: (name) => {
        'token_present': name == 'notion',
      },
    );
    final r = await tool.run({'connection': 'notion'}, ctx());
    expect(r.isError, isFalse);
    expect(r.content, contains('notion'));
    expect(r.content, contains('tersimpan'));
    expect(r.content.contains('at-xyz'), isFalse);
  });
}
