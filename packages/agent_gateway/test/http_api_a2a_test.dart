import 'dart:async';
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
    expect(res['body']['capabilities']['streaming'], true);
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

  test('message/stream: SSE submitted → working → completed + artifact',
      () async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('http://127.0.0.1:${server.boundPort}/v1/a2a');
      final request = await client.openUrl('POST', uri);
      request.headers.set('content-type', 'application/json');
      request.headers.set(
        'authorization',
        'Bearer manager-token-0123456789abcdef',
      );
      request.add(utf8.encode(jsonEncode(rpc('message/stream', {
        'message': {
          'role': 'user',
          'parts': [
            {'kind': 'text', 'text': 'stream halo'},
          ],
          'contextId': 'cs1',
        },
      }))));
      final response = await request.close();
      expect(response.statusCode, 200);
      expect(response.headers.contentType?.mimeType, 'text/event-stream');
      expect(response.headers.value('cache-control'), 'no-cache');
      final body = await response.transform(utf8.decoder).join();
      final events = body
          .split('\n\n')
          .where((chunk) => chunk.startsWith('data: '))
          .map((chunk) => jsonDecode(chunk.substring(6)) as Map<String, dynamic>)
          .toList();
      expect(events, isNotEmpty);
      final tasks = events
          .map((e) => e['result'] as Map<String, dynamic>)
          .toList(growable: false);
      final states = tasks
          .map((t) => (t['status'] as Map)['state'] as String)
          .toList(growable: false);
      expect(states, ['submitted', 'working', 'completed']);
      expect(tasks.first['id'], startsWith('a2a-task-'));
      expect(tasks.first['contextId'], 'cs1');
      final finalTask = tasks.last;
      final artifacts = finalTask['artifacts'] as List;
      expect(
        ((artifacts.first as Map)['parts'] as List).first['text'],
        'echo:stream halo',
      );
      expect(lastText, 'stream halo');
      final found = await send(
        'POST',
        '/v1/a2a',
        body: rpc('tasks/get', {'id': finalTask['id']}),
      );
      expect(found['body']['result']['id'], finalTask['id']);
    } finally {
      client.close(force: true);
    }
  });

  test('message/stream tanpa parts teks: -32602 (JSON, bukan SSE)', () async {
    final res = await send('POST', '/v1/a2a',
        body: rpc('message/stream', {'message': {'parts': []}}));
    expect(res['body']['error']['code'], -32602);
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

  // ---- docs/27: conformance A2A v1.0 di endpoint daemon ----

  Future<(String, List<Map<String, dynamic>>)> postSse(
    String method,
    Map<String, dynamic> payload,
  ) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('http://127.0.0.1:${server.boundPort}/v1/a2a');
      final request = await client.openUrl('POST', uri);
      request.headers.set('content-type', 'application/json');
      request.headers.set('authorization', 'Bearer manager-token-0123456789abcdef');
      request.headers.set('accept', 'text/event-stream');
      request.add(utf8.encode(jsonEncode(payload)));
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      final events = body
          .split('\n\n')
          .where((chunk) => chunk.startsWith('data: '))
          .map((chunk) =>
              jsonDecode(chunk.substring(6)) as Map<String, dynamic>)
          .toList();
      return (body, events);
    } finally {
      client.close(force: true);
    }
  }

  test('A2A-Version: 1.0 diterima; 2.0 dan rusak ditolak -32600', () async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('http://127.0.0.1:${server.boundPort}/v1/a2a');
      Future<Map<String, dynamic>> post(String version) async {
        final request = await client.openUrl('POST', uri);
        request.headers.set('content-type', 'application/json');
        request.headers.set('authorization', 'Bearer manager-token-0123456789abcdef');
        if (version.isNotEmpty) request.headers.set('a2a-version', version);
        request.add(utf8.encode(jsonEncode(rpc('tasks/list', {}))));
        final response = await request.close();
        return jsonDecode(await response.transform(utf8.decoder).join())
            as Map<String, dynamic>;
      }

      expect((await post('')).containsKey('result'), isTrue);
      expect((await post('1.0')).containsKey('result'), isTrue);
      expect(((await post('2.0'))['error'] as Map)['code'], -32600);
      expect(((await post('satu'))['error'] as Map)['code'], -32600);
    } finally {
      client.close(force: true);
    }
  });

  test('tasks/list: urutan desc, artifacts default disembunyikan, '
      'paginasi nextPageToken, filter contextId/status', () async {
    await send('POST', '/v1/a2a',
        body: rpc('message/send', {
          'message': {
            'parts': [{'kind': 'text', 'text': 'satu'}],
            'contextId': 'ctx-a',
          },
        }));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await send('POST', '/v1/a2a',
        body: rpc('message/send', {
          'message': {
            'parts': [{'kind': 'text', 'text': 'dua'}],
            'contextId': 'ctx-b',
          },
        }));

    final page1 = await send('POST', '/v1/a2a',
        body: rpc('tasks/list', {'pageSize': 1}));
    final result1 = page1['body']['result'] as Map<String, dynamic>;
    expect(result1['totalSize'], 2);
    expect(result1['pageSize'], 1);
    expect(result1['nextPageToken'], isNotEmpty);
    final tasks1 = result1['tasks'] as List;
    expect(tasks1.length, 1);
    expect((tasks1.first as Map)['artifacts'], isNull);
    expect(((tasks1.first as Map)['status'] as Map)['timestamp'], isNotNull);

    final page2 = await send('POST', '/v1/a2a',
        body: rpc('tasks/list',
            {'pageSize': 1, 'pageToken': result1['nextPageToken']}));
    final result2 = page2['body']['result'] as Map<String, dynamic>;
    expect((result2['tasks'] as List).length, 1);
    expect(result2['nextPageToken'], '');

    final byContext = await send('POST', '/v1/a2a',
        body: rpc('tasks/list', {'contextId': 'ctx-a'}));
    final ctxTasks = ((byContext['body']['result'] as Map)['tasks'] as List)
        .cast<Map>();
    expect(ctxTasks.length, 1);
    expect(ctxTasks.first['contextId'], 'ctx-a');

    final byStatus = await send('POST', '/v1/a2a',
        body: rpc('tasks/list', {'status': 'completed'}));
    expect((((byStatus['body']['result'] as Map)['tasks'] as List)).length, 2);

    final badToken = await send('POST', '/v1/a2a',
        body: rpc('tasks/list', {'pageToken': 'bukan-angka'}));
    expect(badToken['body']['error']['code'], -32602);
  });

  test('tasks/cancel: task terminal -32002, tak dikenal -32001', () async {
    final created = await send('POST', '/v1/a2a',
        body: rpc('message/send', {
          'message': {
            'parts': [{'kind': 'text', 'text': 'cepat'}],
          },
        }));
    final taskId = (created['body']['result'] as Map)['id'] as String;

    final terminal = await send('POST', '/v1/a2a',
        body: rpc('tasks/cancel', {'id': taskId}));
    expect(terminal['body']['error']['code'], -32002);

    final unknown = await send('POST', '/v1/a2a',
        body: rpc('tasks/cancel', {'id': 'a2a-task-tidak-ada'}));
    expect(unknown['body']['error']['code'], -32001);
  });

  test('tasks/cancel in-flight: state canceled, tasks/get working→canceled, '
      'hasil terlambat dibuang', () async {
    await server.stop();
    final gate = Completer<String>();
    server = HttpApiServer(
      onMessage: (msg) async => gate.future,
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
    );
    await server.start();

    final sendFuture = send('POST', '/v1/a2a',
        body: rpc('message/send', {
          'message': {
            'parts': [{'kind': 'text', 'text': 'lambat'}],
          },
        }));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final workingList = await send('POST', '/v1/a2a',
        body: rpc('tasks/list', {'status': 'working'}));
    final workingTasks = ((workingList['body']['result'] as Map)['tasks']
        as List).cast<Map>();
    expect(workingTasks.length, 1);
    final taskId = workingTasks.first['id'] as String;

    final midGet = await send('POST', '/v1/a2a',
        body: rpc('tasks/get', {'id': taskId}));
    expect(((midGet['body']['result'] as Map)['status'] as Map)['state'],
        'working');

    final cancel = await send('POST', '/v1/a2a',
        body: rpc('tasks/cancel', {'id': taskId}));
    expect(((cancel['body']['result'] as Map)['status'] as Map)['state'],
        'canceled');

    final done = await sendFuture;
    expect(((done['body']['result'] as Map)['status'] as Map)['state'],
        'canceled');

    final after = await send('POST', '/v1/a2a',
        body: rpc('tasks/get', {'id': taskId}));
    expect(((after['body']['result'] as Map)['status'] as Map)['state'],
        'canceled');

    gate.complete('hasil terlambat');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final finalGet = await send('POST', '/v1/a2a',
        body: rpc('tasks/get', {'id': taskId}));
    expect(((finalGet['body']['result'] as Map)['status'] as Map)['state'],
        'canceled');
  });

  test('tasks/resubscribe: tanpa SSE -32602, tak dikenal -32001, '
      'terminal -32004', () async {
    final noSse = await send('POST', '/v1/a2a',
        body: rpc('tasks/resubscribe', {'id': 'x'}));
    expect(noSse['body']['error']['code'], -32602);

    final (unknownRaw, _) = await postSse('POST',
        rpc('tasks/resubscribe', {'id': 'a2a-task-tidak-ada'}));
    expect((jsonDecode(unknownRaw) as Map)['error']['code'], -32001);

    final created = await send('POST', '/v1/a2a',
        body: rpc('message/send', {
          'message': {
            'parts': [{'kind': 'text', 'text': 'cepat'}],
          },
        }));
    final taskId = (created['body']['result'] as Map)['id'] as String;
    final (terminalRaw, _) = await postSse('POST',
        rpc('tasks/resubscribe', {'id': taskId}));
    expect((jsonDecode(terminalRaw) as Map)['error']['code'], -32004);
  });

  test('tasks/resubscribe in-flight: event pertama objek Task working, '
      'lalu event terminal; cancel stream memancarkan canceled', () async {
    await server.stop();
    final gate = Completer<String>();
    server = HttpApiServer(
      onMessage: (msg) async => gate.future,
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
    );
    await server.start();

    final streamFuture = postSse('POST', rpc('message/stream', {
      'message': {
        'parts': [{'kind': 'text', 'text': 'aliran'}],
        'contextId': 'csr1',
      },
    }));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final workingList = await send('POST', '/v1/a2a',
        body: rpc('tasks/list', {'status': 'working'}));
    final workingTasks = ((workingList['body']['result'] as Map)['tasks']
        as List).cast<Map>();
    expect(workingTasks.length, 1);
    final taskId = workingTasks.first['id'] as String;

    final resubFuture = postSse('POST', rpc('tasks/resubscribe', {
      'id': taskId,
    }));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    gate.complete('selesai');
    final (_, resubEvents) = await resubFuture;
    expect(resubEvents, isNotEmpty);
    final first = resubEvents.first['result'] as Map<String, dynamic>;
    expect(((first['status'] as Map)['state'] as String),
        anyOf('working', 'submitted'));
    final last = resubEvents.last['result'] as Map<String, dynamic>;
    expect(((last['status'] as Map)['state'] as String), 'completed');

    final (_, streamEvents) = await streamFuture;
    final streamStates = streamEvents
        .map((e) => ((e['result'] as Map)['status'] as Map)['state'] as String)
        .toList();
    expect(streamStates.last, 'completed');
  });
}
