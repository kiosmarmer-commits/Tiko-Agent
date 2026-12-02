import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  Future<(McpHttpServer, HttpClient)> start({
    String? authToken,
    Duration keepAliveInterval = const Duration(seconds: 15),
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
      keepAliveInterval: keepAliveInterval,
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

  test('GET tanpa session -> 400; session tak dikenal -> 404; content-type salah -> 415',
      () async {
    final (server, client) = await start();
    try {
      final get = await client
          .getUrl(Uri.parse('http://127.0.0.1:${server.boundPort}/mcp'));
      final getRes = await get.close();
      expect(getRes.statusCode, 400);

      final getUnknown = await client
          .getUrl(Uri.parse('http://127.0.0.1:${server.boundPort}/mcp'));
      getUnknown.headers.set('Mcp-Session-Id', 'mcp-tidak-ada');
      final getUnknownRes = await getUnknown.close();
      expect(getUnknownRes.statusCode, 404);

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

  test('POST dengan Accept: text/event-stream dijawab aliran SSE', () async {
    final (server, client) = await start();
    try {
      final init = await post(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {'protocolVersion': '2025-03-26'},
      });
      final sid = init.headers.value('mcp-session-id');
      await utf8.decoder.bind(init).join();

      final req = await client.post('127.0.0.1', server.boundPort!, '/mcp');
      req.headers.contentType = ContentType.json;
      req.headers.set(HttpHeaders.acceptHeader, 'application/json, text/event-stream');
      req.headers.set('Mcp-Session-Id', sid!);
      req.write(jsonEncode({
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'tools/call',
        'params': {
          'name': 'echo',
          'arguments': {'text': 'sse'},
        },
      }));
      final res = await req.close();
      expect(res.statusCode, 200);
      expect(res.headers.contentType?.mimeType, 'text/event-stream');
      final body = await utf8.decoder.bind(res).join();
      expect(body, startsWith('event: message\ndata: '));
      final dataLine = body
          .split('\n')
          .firstWhere((l) => l.startsWith('data: '))
          .substring('data: '.length);
      final decoded = jsonDecode(dataLine) as Map<String, dynamic>;
      expect(decoded['id'], 2);
      expect(decoded['result']['content'][0]['text'], 'echo:sse');
    } finally {
      client.close();
      await server.stop();
    }
  });

  test('GET membuka stream SSE per sesi dengan keep-alive', () async {
    final (server, client) = await start(keepAliveInterval: const Duration(milliseconds: 50));
    try {
      final init = await post(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {'protocolVersion': '2025-03-26'},
      });
      final sid = init.headers.value('mcp-session-id');
      await utf8.decoder.bind(init).join();

      final get = await client
          .getUrl(Uri.parse('http://127.0.0.1:${server.boundPort}/mcp'));
      get.headers.set('Mcp-Session-Id', sid!);
      get.persistentConnection = false;
      final res = await get.close();
      expect(res.statusCode, 200);
      expect(res.headers.contentType?.mimeType, 'text/event-stream');
      expect(res.headers.value('mcp-session-id'), sid);

      var keepalives = 0;
      await for (final chunk in utf8.decoder.bind(res)) {
        keepalives += ': keepalive'.allMatches(chunk).length;
        if (keepalives >= 3) break;
      }
      expect(keepalives, greaterThanOrEqualTo(3));
    } finally {
      client.close();
      await server.stop();
    }
  });

  test('DELETE menutup stream SSE GET yang terbuka', () async {
    final (server, client) = await start();
    try {
      final init = await post(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {'protocolVersion': '2025-03-26'},
      });
      final sid = init.headers.value('mcp-session-id');
      await utf8.decoder.bind(init).join();

      final get = await client
          .getUrl(Uri.parse('http://127.0.0.1:${server.boundPort}/mcp'));
      get.headers.set('Mcp-Session-Id', sid!);
      get.persistentConnection = false;
      final res = await get.close();
      expect(res.statusCode, 200);
      final iterator = StreamIterator<String>(utf8.decoder.bind(res));
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current, contains(': keepalive'));

      final del = await client
          .openUrl('DELETE', Uri.parse('http://127.0.0.1:${server.boundPort}/mcp'));
      del.headers.set('Mcp-Session-Id', sid);
      final delRes = await del.close();
      expect(delRes.statusCode, 204);
      await delRes.drain<void>();

      // Stream GET harus selesai (server menutup response-nya).
      expect(
        await iterator.moveNext().timeout(const Duration(seconds: 5)),
        isFalse,
      );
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
