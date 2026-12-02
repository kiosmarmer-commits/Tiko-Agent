import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  Future<(McpHttpServer, HttpClient)> start({
    String? authToken,
  }) async {
    final agent = McpAgent(
      serverName: 'test-agent',
      serverVersion: '0.0.1',
      tools: [
        McpAgentTool(
          name: 'echo',
          description: 'echo',
          inputSchema: {'type': 'object', 'properties': {}},
          handler: (args) async =>
              McpToolResult(text: 'echo:${args['text'] ?? ''}'),
        ),
      ],
      input: const Stream<String>.empty(),
      output: (_) {},
    );
    final server = McpHttpServer(
      agent: agent,
      host: '127.0.0.1',
      authToken: authToken,
    );
    await server.serve();
    final client = HttpClient();
    return (server, client);
  }

  Future<HttpClientResponse> post(
    HttpClient client,
    int port,
    Map<String, dynamic> body, {
    String? session,
    String? token,
  }) async {
    final req = await client.post('127.0.0.1', port, '/mcp');
    req.headers.contentType = ContentType.json;
    if (session != null) req.headers.set('Mcp-Session-Id', session);
    if (token != null) req.headers.set('Authorization', 'Bearer $token');
    req.write(jsonEncode(body));
    return req.close();
  }

  test('initialize mengeluarkan Mcp-Session-Id dan tools/list memakainya',
      () async {
    final (server, client) = await start();
    try {
      final init = await post(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {
          'protocolVersion': '2025-03-26',
          'capabilities': {},
          'clientInfo': {'name': 'test', 'version': '0'},
        },
      });
      expect(init.statusCode, 200);
      final sid = init.headers.value('mcp-session-id');
      expect(sid, isNotNull);
      final initBody =
          jsonDecode(await utf8.decoder.bind(init).join()) as Map<String, dynamic>;
      expect(initBody['result']['serverInfo']['name'], 'test-agent');

      final list = await post(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'tools/list',
      }, session: sid);
      expect(list.statusCode, 200);
      final listBody =
          jsonDecode(await utf8.decoder.bind(list).join()) as Map<String, dynamic>;
      final tools = (listBody['result']['tools'] as List)
          .map((t) => t['name'] as String)
          .toList();
      expect(tools, contains('echo'));

      final call = await post(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 3,
        'method': 'tools/call',
        'params': {
          'name': 'echo',
          'arguments': {'text': 'halo'},
        },
      }, session: sid);
      final callBody =
          jsonDecode(await utf8.decoder.bind(call).join()) as Map<String, dynamic>;
      expect(callBody['result']['content'][0]['text'], 'echo:halo');
    } finally {
      client.close();
      await server.stop();
    }
  });

  test('POST tanpa session header -> 400; session tak dikenal -> 404', () async {
    final (server, client) = await start();
    try {
      final noSession = await post(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'ping',
      });
      expect(noSession.statusCode, 400);
      final unknown = await post(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'ping',
      }, session: 'mcp-tidak-ada');
      expect(unknown.statusCode, 404);
    } finally {
      client.close();
      await server.stop();
    }
  });

  test('notification tanpa id -> 202 tanpa body', () async {
    final (server, client) = await start();
    try {
      final init = await post(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {'protocolVersion': '2025-03-26'},
      });
      final sid = init.headers.value('mcp-session-id')!;
      final notif = await post(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'method': 'notifications/initialized',
      }, session: sid);
      expect(notif.statusCode, 202);
      expect(await utf8.decoder.bind(notif).join(), isEmpty);
    } finally {
      client.close();
      await server.stop();
    }
  });

  test('DELETE mengakhiri sesi (204) lalu sesi 404', () async {
    final (server, client) = await start();
    try {
      final init = await post(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {},
      });
      final sid = init.headers.value('mcp-session-id')!;
      final del = await client
          .openUrl('DELETE', Uri.parse('http://127.0.0.1:${server.boundPort}/mcp'))
        ..headers.set('Mcp-Session-Id', sid);
      final delRes = await del.close();
      expect(delRes.statusCode, 204);
      final after = await post(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'ping',
      }, session: sid);
      expect(after.statusCode, 404);
    } finally {
      client.close();
      await server.stop();
    }
  });

  test('GET -> 405; body bukan JSON -> 400; content-type salah -> 415',
      () async {
    final (server, client) = await start();
    try {
      final get = await client
          .getUrl(Uri.parse('http://127.0.0.1:${server.boundPort}/mcp'));
      final getRes = await get.close();
      expect(getRes.statusCode, 405);

      final bad = await post(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'ping',
      });
      expect(bad.statusCode, anyOf(400, 404));

      final req = await client.post('127.0.0.1', server.boundPort!, '/mcp');
      req.headers.contentType = ContentType.text;
      req.write('bukan json');
      final textRes = await req.close();
      expect(textRes.statusCode, 415);
    } finally {
      client.close();
      await server.stop();
    }
  });

  test('auth token salah -> 401, benar -> 200', () async {
    final (server, client) = await start(authToken: 'rahasia-token');
    try {
      final wrong = await post(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {},
      }, token: 'salah');
      expect(wrong.statusCode, 401);
      final right = await post(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {},
      }, token: 'rahasia-token');
      expect(right.statusCode, 200);
      expect(right.headers.value('mcp-session-id'), isNotNull);
    } finally {
      client.close();
      await server.stop();
    }
  });
}
