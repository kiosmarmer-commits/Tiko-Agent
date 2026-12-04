import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  Future<(McpHttpServer, HttpClient)> start() async {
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
        McpAgentTool(
          name: 'boom',
          description: 'gagal',
          inputSchema: {'type': 'object', 'properties': {}},
          handler: (args) async => throw StateError('meledak'),
        ),
        McpAgentTool(
          name: 'butuh-input',
          description: 'minta input lalu selesaikan',
          inputSchema: {'type': 'object', 'properties': {}},
          handler: (args) async {
            final answers = args['inputResponses'] as Map<String, dynamic>?;
            if (answers == null || answers['opcode'] == null) {
              return McpToolResult(
                text: 'butuh input',
                inputRequests: const {
                  'opcode': {
                    'method': 'elicitation/create',
                    'params': {'message': 'Sebutkan opcode'},
                  },
                },
              );
            }
            return McpToolResult(text: 'selesai:${answers['opcode']}');
          },
        ),
      ],
      input: const Stream<String>.empty(),
      output: (_) {},
    );
    final server = McpHttpServer(agent: agent, host: '127.0.0.1');
    await server.serve();
    final client = HttpClient();
    return (server, client);
  }

  Future<Map<String, dynamic>> postStateless(
    HttpClient client,
    int port,
    Map<String, dynamic> body, {
    String? method,
    String? name,
  }) async {
    final req = await client.post('127.0.0.1', port, '/mcp');
    req.headers.contentType = ContentType.json;
    req.headers.set('Mcp-Protocol-Version', '2026-07-28');
    req.headers.set('Mcp-Method', method ?? (body['method'] as String? ?? ''));
    if (name != null) req.headers.set('Mcp-Name', name);
    req.write(jsonEncode(body));
    final resp = await req.close();
    final text = await utf8.decoder.bind(resp).join();
    return {
      'status': resp.statusCode,
      if (text.isNotEmpty) 'body': jsonDecode(text),
    };
  }

  test('stateless: tools/list tanpa sesi/initialize, resultType + ttlMs', () async {
    final (server, client) = await start();
    try {
      final resp = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/list',
      });
      expect(resp['status'], 200);
      final body = resp['body'] as Map<String, dynamic>;
      expect(body.containsKey('error'), isFalse);
      final result = body['result'] as Map<String, dynamic>;
      expect(result['resultType'], 'complete');
      expect(result['ttlMs'], 60000);
      expect(result['cacheScope'], 'server');
      final tools = result['tools'] as List;
      expect(tools.map((t) => t['name']), containsAll(['echo', 'boom']));
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('stateless: tools/call tanpa initialize menghasilkan result lengkap', () async {
    final (server, client) = await start();
    try {
      final resp = await postStateless(
        client,
        server.boundPort!,
        {
          'jsonrpc': '2.0',
          'id': 7,
          'method': 'tools/call',
          'params': {'name': 'echo', 'arguments': {'text': 'hai'}},
        },
        name: 'echo',
      );
      expect(resp['status'], 200);
      final body = resp['body'] as Map<String, dynamic>;
      final result = body['result'] as Map<String, dynamic>;
      expect(result['resultType'], 'complete');
      expect((result['content'] as List).first['text'], 'echo:hai');
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('stateless: Mcp-Method header mismatch ditolak -32602', () async {
    final (server, client) = await start();
    try {
      final resp = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/list',
      }, method: 'tools/call');
      expect(resp['status'], 200);
      final body = resp['body'] as Map<String, dynamic>;
      expect(body['error']['code'], -32602);
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('stateless: Mcp-Name header mismatch ditolak -32602', () async {
    final (server, client) = await start();
    try {
      final resp = await postStateless(
        client,
        server.boundPort!,
        {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/call',
          'params': {'name': 'echo', 'arguments': {}},
        },
        name: 'boom',
      );
      expect(resp['status'], 200);
      final body = resp['body'] as Map<String, dynamic>;
      expect(body['error']['code'], -32602);
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('stateless: header Mcp-Method hilang ditolak -32602', () async {
    final (server, client) = await start();
    try {
      final req = await client.post('127.0.0.1', server.boundPort!, '/mcp');
      req.headers.contentType = ContentType.json;
      req.headers.set('Mcp-Protocol-Version', '2026-07-28');
      req.write(jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'tools/list'}));
      final resp = await req.close();
      final body = jsonDecode(await utf8.decoder.bind(resp).join())
          as Map<String, dynamic>;
      expect(body['error']['code'], -32602);
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('stateless: server/discover memuat serverInfo + extension tasks',
      () async {
    final (server, client) = await start();
    try {
      final resp = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 3,
        'method': 'server/discover',
      });
      expect(resp['status'], 200);
      final result = (resp['body'] as Map<String, dynamic>)['result']
          as Map<String, dynamic>;
      expect(result['protocolVersion'], '2026-07-28');
      expect((result['serverInfo'] as Map)['name'], 'test-agent');
      expect(result['resultType'], 'complete');
      final extensions = result['extensions'] as Map<String, dynamic>;
      expect(
        extensions.containsKey('io.modelcontextprotocol/tasks'),
        isTrue,
      );
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('stateless tasks: tools/call + task → poll tasks/get sampai completed',
      () async {
    final (server, client) = await start();
    try {
      final create = await postStateless(
        client,
        server.boundPort!,
        {
          'jsonrpc': '2.0',
          'id': 10,
          'method': 'tools/call',
          'params': {
            'name': 'echo',
            'arguments': {'text': 'async'},
            'task': {},
          },
        },
        name: 'echo',
      );
      final createBody = create['body'] as Map<String, dynamic>;
      expect(createBody.containsKey('error'), isFalse);
      final createResult = createBody['result'] as Map<String, dynamic>;
      expect(createResult['resultType'], 'task');
      final task = createResult['task'] as Map<String, dynamic>;
      expect(task['status'], 'working');

      Map<String, dynamic>? pollResult;
      for (var i = 0; i < 50; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final poll = await postStateless(client, server.boundPort!, {
          'jsonrpc': '2.0',
          'id': 11,
          'method': 'tasks/get',
          'params': {'taskId': task['taskId']},
        });
        final body = poll['body'] as Map<String, dynamic>;
        pollResult = body['result'] as Map<String, dynamic>?;
        if (pollResult?['task']['status'] != 'working') break;
      }
      expect(pollResult, isNotNull);
      expect(pollResult!['task']['status'], 'completed');
      final result = pollResult['result'] as Map<String, dynamic>;
      expect((result['content'] as List).first['text'], 'echo:async');
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('stateless tasks: tasks/get taskId tidak dikenal → -32602', () async {
    final (server, client) = await start();
    try {
      final resp = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 12,
        'method': 'tasks/get',
        'params': {'taskId': 'task-tidak-ada'},
      });
      final body = resp['body'] as Map<String, dynamic>;
      expect(body['error']['code'], -32602);
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('stateless tasks: tasks/cancel membatalkan task', () async {
    final (server, client) = await start();
    try {
      final create = await postStateless(
        client,
        server.boundPort!,
        {
          'jsonrpc': '2.0',
          'id': 20,
          'method': 'tools/call',
          'params': {'name': 'boom', 'arguments': {}, 'task': {}},
        },
        name: 'boom',
      );
      final task = ((create['body'] as Map)['result'] as Map)['task']
          as Map<String, dynamic>;
      final cancel = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 21,
        'method': 'tasks/cancel',
        'params': {'taskId': task['taskId']},
      });
      final body = cancel['body'] as Map<String, dynamic>;
      expect(body.containsKey('error'), isFalse);
      expect((body['result'] as Map)['task']['status'], 'cancelled');
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('jalur legacy session-based tetap bekerja (regresi)', () async {
    final (server, client) = await start();
    try {
      final req = await client.post('127.0.0.1', server.boundPort!, '/mcp');
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {'protocolVersion': '2025-06-18'},
      }));
      final init = await req.close();
      expect(init.statusCode, 200);
      final sid = init.headers.value('mcp-session-id');
      expect(sid, isNotNull);
      final initBody = jsonDecode(await utf8.decoder.bind(init).join())
          as Map<String, dynamic>;
      expect((initBody['result'] as Map)['protocolVersion'], '2025-06-18');

      final req2 = await client.post('127.0.0.1', server.boundPort!, '/mcp');
      req2.headers.contentType = ContentType.json;
      req2.headers.set('Mcp-Session-Id', sid!);
      req2.write(jsonEncode({'jsonrpc': '2.0', 'id': 2, 'method': 'ping'}));
      final ping = await req2.close();
      final pingBody = jsonDecode(await utf8.decoder.bind(ping).join())
          as Map<String, dynamic>;
      expect(pingBody['result'], {});
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('stateless SEP-2663: task handle unsolicited bila extension dideklarasikan',
      () async {
    final (server, client) = await start();
    try {
      final unsolicited = await postStateless(
        client,
        server.boundPort!,
        {
          'jsonrpc': '2.0',
          'id': 30,
          'method': 'tools/call',
          'params': {
            'name': 'echo',
            'arguments': {'text': 'tanpa-flag'},
            '_meta': {
              'io.modelcontextprotocol/tasks': {'version': '1.0'},
            },
          },
        },
        name: 'echo',
      );
      final unsolicitedBody = unsolicited['body'] as Map<String, dynamic>;
      expect(unsolicitedBody.containsKey('error'), isFalse);
      final unsolicitedResult = unsolicitedBody['result'] as Map<String, dynamic>;
      expect(unsolicitedResult['resultType'], 'task');

      final normal = await postStateless(
        client,
        server.boundPort!,
        {
          'jsonrpc': '2.0',
          'id': 31,
          'method': 'tools/call',
          'params': {
            'name': 'echo',
            'arguments': {'text': 'langsung'},
          },
        },
        name: 'echo',
      );
      final normalResult = (normal['body'] as Map<String, dynamic>)['result']
          as Map<String, dynamic>;
      expect(normalResult['resultType'], isNot('task'));
      expect((normalResult['content'] as List).first['text'], 'echo:langsung');
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('stateless SEP-2663: tasks/update menjawab input_required task',
      () async {
    final (server, client) = await start();
    try {
      final create = await postStateless(
        client,
        server.boundPort!,
        {
          'jsonrpc': '2.0',
          'id': 40,
          'method': 'tools/call',
          'params': {
            'name': 'butuh-input',
            'arguments': {},
            'task': {},
          },
        },
        name: 'butuh-input',
      );
      final createResult =
          (create['body'] as Map<String, dynamic>)['result'] as Map<String, dynamic>;
      expect(createResult['resultType'], 'task');
      final taskId =
          (createResult['task'] as Map<String, dynamic>)['taskId'] as String;

      Map<String, dynamic>? polled;
      for (var i = 0; i < 50; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final poll = await postStateless(client, server.boundPort!, {
          'jsonrpc': '2.0',
          'id': 41,
          'method': 'tasks/get',
          'params': {'taskId': taskId},
        });
        polled = (poll['body'] as Map<String, dynamic>)['result']
            as Map<String, dynamic>?;
        if (polled?['task']['status'] != 'working') break;
      }
      expect(polled!['task']['status'], 'input_required');
      expect((polled['task']['inputRequests'] as Map).containsKey('opcode'),
          isTrue);

      final update = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 42,
        'method': 'tasks/update',
        'params': {
          'taskId': taskId,
          'inputResponses': {'opcode': 'RUN-42'},
        },
      });
      expect((update['body'] as Map<String, dynamic>).containsKey('error'),
          isFalse);

      Map<String, dynamic>? finalPoll;
      for (var i = 0; i < 50; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final poll = await postStateless(client, server.boundPort!, {
          'jsonrpc': '2.0',
          'id': 43,
          'method': 'tasks/get',
          'params': {'taskId': taskId},
        });
        finalPoll = (poll['body'] as Map<String, dynamic>)['result']
            as Map<String, dynamic>?;
        if (finalPoll?['task']['status'] == 'completed') break;
      }
      expect(finalPoll!['task']['status'], 'completed');
      final result = finalPoll['result'] as Map<String, dynamic>;
      expect((result['content'] as List).first['text'], 'selesai:RUN-42');
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('stateless SEP-2663: tasks/update ke task non-menunggu → -32602',
      () async {
    final (server, client) = await start();
    try {
      final update = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 50,
        'method': 'tasks/update',
        'params': {
          'taskId': 'task-tidak-ada',
          'inputResponses': {'x': 1},
        },
      });
      final body = update['body'] as Map<String, dynamic>;
      expect(body['error']['code'], -32602);
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('stateless: error code custom dalam rentang implementation-defined',
      () async {
    final (server, client) = await start();
    try {
      final resp = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 60,
        'method': 'tasks/get',
        'params': {'taskId': 'task-tidak-ada'},
      });
      // -32602 = error protokol JSON-RPC, di luar partisi server-error.
      final code =
          ((resp['body'] as Map<String, dynamic>)['error'] as Map)['code'] as int;
      expect(code, -32602);
      // Partisi 2026-07-28: -32000..-32019 implementation-defined,
      // -32020..-32099 reserved untuk spec — tidak boleh tumpang tindih.
      expect(
        McpHttpServer.errSpecReservedStart,
        McpHttpServer.errImplementationDefinedEnd - 1,
      );
      expect(
        McpHttpServer.errSpecReservedEnd,
        lessThan(McpHttpServer.errSpecReservedStart),
      );
    } finally {
      await server.stop();
      client.close();
    }
  });
}
