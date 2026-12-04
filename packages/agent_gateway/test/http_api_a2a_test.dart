import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// A2A interop (docs/26): GET `/.well-known/agent-card.json` dan POST
/// `/v1/a2a` JSON-RPC 2.0 (message/send, tasks/get) di dalam auth bearer.
void main() {
  late HttpApiServer server;
  late String lastText;

  HttpApiServer build() => HttpApiServer(
        onMessage: (msg) async {
          lastText = msg.text;
          return 'echo:${msg.text}';
        },
        authToken: 'manager-token-0123456789abcdef',
        port: 0,
      );

  setUp(() async {
    lastText = '';
    server = build();
    await server.start();
  });

  tearDown(() async {
    await server.stop();
  });

  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    Object? body,
    bool auth = true,
  }) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('http://127.0.0.1:${server.boundPort}$path');
      final request = await client.openUrl(method, uri);
      request.headers.set('content-type', 'application/json');
      if (auth) {
        request.headers.set(
          'authorization',
          'Bearer manager-token-0123456789abcdef',
        );
      }
      if (body != null) request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      return {
        'status': response.statusCode,
        'body': text.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(text) as Map<String, dynamic>,
      };
    } finally {
      client.close(force: true);
    }
  }

  Map<String, dynamic> rpc(String method, Object? params, {Object? id}) =>
      {'jsonrpc': '2.0', 'id': id ?? 1, 'method': method, 'params': params};

  test('tanpa auth: agent card 401', () async {
    final res = await send('GET', '/.well-known/agent-card.json', auth: false);
    expect(res['status'], 401);
  });

  test('agent card: 200 dengan nama, url, capabilities', () async {
    final res = await send('GET', '/.well-known/agent-card.json');
    expect(res['status'], 200);
    expect(res['body']['name'], 'Tiko-Agent');
    expect(res['body']['protocolVersion'], '1.0');
    expect(res['body']['url'], contains('/v1/a2a'));
    expect(res['body']['capabilities']['streaming'], false);
    expect(
      (res['body']['securitySchemes'] as Map)['bearer']['scheme'],
      'bearer',
    );
    expect((res['body']['skills'] as List), isNotEmpty);
  });

  test('message/send: task completed dengan jawaban onMessage', () async {
    final res = await send('POST', '/v1/a2a',
        body: rpc('message/send', {
          'message': {
            'role': 'user',
            'parts': [
              {'kind': 'text', 'text': 'halo tiko'},
            ],
            'contextId': 'c1',
          },
        }, id: 7));
    expect(res['status'], 200);
    expect(res['body']['id'], 7);
    final task = res['body']['result'] as Map<String, dynamic>;
    expect(task['id'], startsWith('a2a-task-'));
    expect(task['contextId'], 'c1');
    expect(task['status']['state'], 'completed');
    final artifacts = task['artifacts'] as List;
    expect(
      ((artifacts.first as Map)['parts'] as List).first['text'],
      'echo:halo tiko',
    );
    expect(lastText, 'halo tiko');
  });

  test('tasks/get: task ditemukan, id asing -> -32001', () async {
    final created = await send('POST', '/v1/a2a',
        body: rpc('message/send', {
          'message': {
            'parts': [
              {'kind': 'text', 'text': 'ingat'},
            ],
          },
        }));
    final task = created['body']['result'] as Map<String, dynamic>;
    final found =
        await send('POST', '/v1/a2a', body: rpc('tasks/get', {'id': task['id']}));
    expect(found['body']['result']['id'], task['id']);
    final missing = await send('POST', '/v1/a2a',
        body: rpc('tasks/get', {'id': 'a2a-task-tidak-ada'}));
    expect(missing['body']['error']['code'], -32001);
  });

  test('message/stream: -32601 (streaming false)', () async {
    final res = await send('POST', '/v1/a2a',
        body: rpc('message/stream', {'message': {'parts': []}}));
    expect(res['body']['error']['code'], -32601);
  });

  test('method asing: -32601', () async {
    final res = await send('POST', '/v1/a2a', body: rpc('bogus/method', {}));
    expect(res['body']['error']['code'], -32601);
  });

  test('message/send tanpa parts teks: -32602', () async {
    final res = await send('POST', '/v1/a2a',
        body: rpc('message/send', {'message': {'parts': []}}));
    expect(res['body']['error']['code'], -32602);
  });

  test('bad params: -32602', () async {
    final res = await send('POST', '/v1/a2a',
        body: rpc('message/send', 'bukan-object'));
    expect(res['body']['error']['code'], -32602);
  });

  test('JSON rusak: -32700', () async {
    final client = HttpClient();
    try {
      final uri = Uri.parse(
        'http://127.0.0.1:${server.boundPort}/v1/a2a',
      );
      final request = await client.openUrl('POST', uri);
      request.headers.set('authorization', 'Bearer manager-token-0123456789abcdef');
      request.add(utf8.encode('{ini-bukan-json'));
      final response = await request.close();
      final body = jsonDecode(await response.transform(utf8.decoder).join())
          as Map<String, dynamic>;
      expect(body['error']['code'], -32700);
    } finally {
      client.close(force: true);
    }
  });
}
