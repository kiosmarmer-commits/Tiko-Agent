import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// Test MRTR (SEP-2322 `input_required`) + SEP-414 trace propagation pada
/// [McpHttpServer]. Semua deterministik: loopback nyata, tanpa jaringan
/// eksternal, tanpa sleep yang tidak perlu.
void main() {
  const traceparent = '00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01';

  Future<(McpHttpServer, HttpClient)> start({
    String? signingKey,
    Duration ttl = const Duration(minutes: 5),
    MrtrInputRequestsBuilder? inputRequests,
    void Function(String, Map<String, dynamic>, Map<dynamic, dynamic>)?
        applyResponses,
  }) async {
    final agent = McpAgent(
      serverName: 'test-agent',
      serverVersion: '0.0.1',
      tools: [
        McpAgentTool(
          name: 'greet',
          description: 'sapa',
          inputSchema: {
            'type': 'object',
            'properties': {
              'name': {'type': 'string'},
            },
            'required': ['name'],
          },
          handler: (args) async =>
              McpToolResult(text: 'halo:${args['name']}'),
        ),
      ],
      input: const Stream<String>.empty(),
      output: (_) {},
    );
    final server = McpHttpServer(
      agent: agent,
      host: '127.0.0.1',
      mrtrSigningKey: signingKey,
      mrtrTtl: ttl,
      mrtrInputRequests: inputRequests,
      mrtrApplyResponses: applyResponses,
    );
    await server.serve();
    return (server, HttpClient());
  }

  Future<({int status, dynamic body, String? sessionId, String? traceEcho})>
      postRaw(
    HttpClient client,
    int port,
    Map<String, dynamic> body, {
    Map<String, String> headers = const {},
  }) async {
    final req = await client.post('127.0.0.1', port, '/mcp');
    req.headers.contentType = ContentType.json;
    headers.forEach(req.headers.set);
    req.write(jsonEncode(body));
    final resp = await req.close();
    final text = await utf8.decoder.bind(resp).join();
    dynamic decoded;
    if (text.isNotEmpty) decoded = jsonDecode(text);
    return (
      status: resp.statusCode,
      body: decoded,
      sessionId: resp.headers.value('mcp-session-id'),
      traceEcho: null,
    );
  }

  Future<Map<String, dynamic>> postStateless(
    HttpClient client,
    int port,
    Map<String, dynamic> body, {
    String? name,
  }) async {
    final resp = await postRaw(client, port, body, headers: {
      'Mcp-Protocol-Version': '2026-07-28',
      'Mcp-Method': body['method'] as String? ?? '',
      if (name != null) 'Mcp-Name': name,
    });
    return {
      'status': resp.status,
      if (resp.body != null) 'body': resp.body,
    };
  }

  Map<String, dynamic> greetParams({
    Object? name,
    bool withCaps = true,
  }) =>
      {
        'name': 'greet',
        'arguments': {
          if (name != null) 'name': name,
        },
        if (withCaps)
          '_meta': {
            'io.modelcontextprotocol/clientCapabilities': {'elicitation': {}},
          },
      };

  test('SEP-414: traceparent valid di-echo ke _meta hasil (stateless)',
      () async {
    final (server, client) = await start();
    try {
      final resp = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': {
          'name': 'greet',
          'arguments': {'name': 'Budi'},
          '_meta': {
            'traceparent': traceparent,
            'io.modelcontextprotocol/clientCapabilities': {'elicitation': {}},
          },
        },
      }, name: 'greet');
      final result = resp['body']['result'] as Map<String, dynamic>;
      final meta = result['_meta'] as Map<String, dynamic>?;
      expect(meta?['traceparent'], traceparent);
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('SEP-414: traceparent invalid diabaikan (fail-soft)', () async {
    final (server, client) = await start();
    try {
      final resp = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': {
          'name': 'greet',
          'arguments': {'name': 'Budi'},
          '_meta': {'traceparent': 'xx-not-valid'},
        },
      }, name: 'greet');
      final result = resp['body']['result'] as Map<String, dynamic>;
      final meta = result['_meta'] as Map<String, dynamic>?;
      expect(meta?['traceparent'], isNull);
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('SEP-414: trace di-echo juga pada jalur legacy (dengan sesi)',
      () async {
    final (server, client) = await start();
    try {
      final init = await postRaw(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {'protocolVersion': '2025-03-26'},
      });
      expect(init.status, 200);
      final sid = init.sessionId!;
      final call = await postRaw(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'tools/call',
        'params': {
          'name': 'greet',
          'arguments': {'name': 'Budi'},
          '_meta': {'traceparent': traceparent},
        },
      }, headers: {'mcp-session-id': sid});
      final result = call.body['result'] as Map<String, dynamic>;
      final meta = result['_meta'] as Map<String, dynamic>?;
      expect(meta?['traceparent'], traceparent);
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('MRTR: argumen wajib hilang + capability elicitation → input_required',
      () async {
    final (server, client) = await start();
    try {
      final resp = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': greetParams(),
      }, name: 'greet');
      final result = resp['body']['result'] as Map<String, dynamic>;
      expect(result['resultType'], 'input_required');
      final requests = result['inputRequests'] as Map<String, dynamic>;
      expect(requests, isNotEmpty);
      final first = requests.values.first as Map<String, dynamic>;
      expect(first['method'], 'elicitation/create');
      expect(first['params']['mode'], 'form');
      expect(result['requestState'], isA<String>());
      expect((result['requestState'] as String).isNotEmpty, isTrue);
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('MRTR: retry dengan inputResponses + requestState → tool jalan',
      () async {
    final (server, client) = await start();
    try {
      final first = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': greetParams(),
      }, name: 'greet');
      final state = first['body']['result']['requestState'] as String;

      final retry = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'tools/call',
        'params': {
          'name': 'greet',
          'arguments': <String, dynamic>{},
          '_meta': greetParams()['_meta'],
          'requestState': state,
          'inputResponses': {
            'arg-name': {
              'content': {'name': 'Budi'},
            },
          },
        },
      }, name: 'greet');
      final result = retry['body']['result'] as Map<String, dynamic>;
      expect(result['resultType'], 'complete');
      expect((result['content'] as List).first['text'], 'halo:Budi');
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('MRTR: requestState tampered → -32602', () async {
    final (server, client) = await start(signingKey: 'kunci-rahasia');
    try {
      final first = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': greetParams(),
      }, name: 'greet');
      final state = first['body']['result']['requestState'] as String;
      final parts = state.split('.');
      final tampered = '${parts[0].substring(0, parts[0].length - 2)}AA'
          '.${parts[1]}';
      final retry = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'tools/call',
        'params': {
          'name': 'greet',
          'arguments': <String, dynamic>{},
          '_meta': greetParams()['_meta'],
          'requestState': tampered,
          'inputResponses': {
            'arg-name': {
              'content': {'name': 'Budi'},
            },
          },
        },
      }, name: 'greet');
      expect(retry['body']['error']['code'], -32602);
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('MRTR: state kedaluwarsa → -32602', () async {
    final (server, client) = await start(ttl: const Duration(milliseconds: 1));
    try {
      final first = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': greetParams(),
      }, name: 'greet');
      final state = first['body']['result']['requestState'] as String;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final retry = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'tools/call',
        'params': {
          'name': 'greet',
          'arguments': <String, dynamic>{},
          '_meta': greetParams()['_meta'],
          'requestState': state,
          'inputResponses': {
            'arg-name': {
              'content': {'name': 'Budi'},
            },
          },
        },
      }, name: 'greet');
      expect(retry['body']['error']['code'], -32602);
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('MRTR: tanpa capability elicitation → dispatch normal', () async {
    final (server, client) = await start();
    try {
      final resp = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': {
          'name': 'greet',
          'arguments': <String, dynamic>{},
        },
      }, name: 'greet');
      final result = resp['body']['result'] as Map<String, dynamic>;
      expect(result['resultType'], 'complete');
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('MRTR: lintas-instance — key sama diterima, key beda ditolak',
      () async {
    final (serverA, clientA) = await start(signingKey: 'shared-secret');
    final (serverB, clientB) = await start(signingKey: 'shared-secret');
    final (serverC, clientC) = await start(signingKey: 'kunci-lain');
    try {
      final first = await postStateless(clientA, serverA.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': greetParams(),
      }, name: 'greet');
      final state = first['body']['result']['requestState'] as String;

      Map<String, dynamic> retryBody(String requestState) => {
            'jsonrpc': '2.0',
            'id': 2,
            'method': 'tools/call',
            'params': {
              'name': 'greet',
              'arguments': <String, dynamic>{},
              '_meta': greetParams()['_meta'],
              'requestState': requestState,
              'inputResponses': {
                'arg-name': {
                  'content': {'name': 'Budi'},
                },
              },
            },
          };

      final okB = await postStateless(
        clientB,
        serverB.boundPort!,
        retryBody(state),
        name: 'greet',
      );
      expect(okB['body']['result']['resultType'], 'complete');

      final rejectC = await postStateless(
        clientC,
        serverC.boundPort!,
        retryBody(state),
        name: 'greet',
      );
      expect(rejectC['body']['error']['code'], -32602);
    } finally {
      await serverA.stop();
      await serverB.stop();
      await serverC.stop();
      clientA.close();
      clientB.close();
      clientC.close();
    }
  });

  test('MRTR: params berubah antar retry (digest mismatch) → -32602',
      () async {
    final (server, client) = await start(signingKey: 'kunci-rahasia');
    try {
      final first = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': greetParams(),
      }, name: 'greet');
      final state = first['body']['result']['requestState'] as String;
      final retry = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'tools/call',
        'params': {
          'name': 'greet',
          'arguments': {'lang': 'id'},
          '_meta': greetParams()['_meta'],
          'requestState': state,
          'inputResponses': {
            'arg-name': {
              'content': {'name': 'Budi'},
            },
          },
        },
      }, name: 'greet');
      expect(retry['body']['error']['code'], -32602);
    } finally {
      await server.stop();
      client.close();
    }
  });

  test('MRTR: hook kustom inputRequests + applyResponses dipakai', () async {
    final (server, client) = await start(
      inputRequests: (method, params, caps) async {
        final arguments = params['arguments'];
        if (arguments is Map && arguments.containsKey('captcha')) return null;
        return {
        'captcha': {
          'method': 'elicitation/create',
          'params': {
            'mode': 'form',
            'message': 'buktikan manusia',
            'requestedSchema': {
              'type': 'object',
              'properties': {
                'captcha': {'type': 'string'},
              },
            },
          },
        },
        };
      },
      applyResponses: (method, params, responses) {
        final answer = responses['captcha'];
        if (answer is Map && answer['content'] is Map) {
          (params['arguments'] as Map)['captcha'] =
              (answer['content'] as Map)['captcha'];
        }
      },
    );
    try {
      final first = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': {
          'name': 'greet',
          'arguments': {'name': 'Budi'},
        },
      }, name: 'greet');
      final result = first['body']['result'] as Map<String, dynamic>;
      expect(result['resultType'], 'input_required');
      final state = result['requestState'] as String;

      final retry = await postStateless(client, server.boundPort!, {
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'tools/call',
        'params': {
          'name': 'greet',
          'arguments': {'name': 'Budi'},
          'requestState': state,
          'inputResponses': {
            'captcha': {
              'content': {'captcha': '7'},
            },
          },
        },
      }, name: 'greet');
      final retryResult = retry['body']['result'] as Map<String, dynamic>;
      expect(retryResult['resultType'], 'complete');
    } finally {
      await server.stop();
      client.close();
    }
  });
}
