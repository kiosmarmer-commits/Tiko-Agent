import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// Test conformance A2A v1.0 (docs/27): `tasks/list`, `tasks/cancel`,
/// `tasks/resubscribe`, header `A2A-Version`, dan record `working` in-flight.
/// Semua deterministic: server loopback nyata, handler digerbangi Completer,
/// tanpa jaringan eksternal.
void main() {
  Future<String> post(
    String base,
    Map<String, dynamic> payload, {
    Map<String, String> headers = const {},
  }) async {
    final response = await HttpClient()
        .postUrl(Uri.parse(base))
        .then((req) async {
      req.headers.contentType = ContentType.json;
      headers.forEach(req.headers.set);
      req.write(jsonEncode(payload));
      return req.close();
    });
    return utf8.decoder.bind(response).join();
  }

  Future<(String, List<String>)> postSse(
    String base,
    Map<String, dynamic> payload,
  ) async {
    final response = await HttpClient()
        .postUrl(Uri.parse(base))
        .then((req) async {
      req.headers.contentType = ContentType.json;
      req.headers.set('accept', 'text/event-stream');
      req.write(jsonEncode(payload));
      return req.close();
    });
    final raw = await utf8.decoder.bind(response).join();
    final events = raw
        .split('\n\n')
        .where((chunk) => chunk.startsWith('data: '))
        .map((chunk) => chunk.substring('data: '.length).trim())
        .where((chunk) => chunk.isNotEmpty)
        .toList();
    return (raw, events);
  }

  Map<String, dynamic> sendParams(String text, {Map<String, dynamic>? extra}) => {
        'message': {
          'role': 'user',
          'kind': 'message',
          'messageId': 'm-${text.hashCode}',
          'parts': [
            {'kind': 'text', 'text': text},
          ],
          ...?extra,
        },
      };

  Map<String, dynamic> rpc(String method, Map<String, dynamic> params,
          {Object? id = 'r1'}) =>
      {
        'jsonrpc': '2.0',
        if (id != null) 'id': id,
        'method': method,
        'params': params,
      };

  test('agent card memuat preferredTransport JSONRPC', () async {
    final server = A2aHttpServer(
      handler: (text, {String? taskId}) async => text,
      port: 0,
    );
    await server.serve();
    addTearDown(server.close);
    final base = 'http://127.0.0.1:${server.boundPort}';

    final cardResp = await HttpClient()
        .getUrl(Uri.parse('$base/.well-known/agent-card.json'))
        .then((req) => req.close());
    final card =
        jsonDecode(await utf8.decoder.bind(cardResp).join()) as Map<String, dynamic>;
    expect(card['protocolVersion'], '1.0');
    expect(card['preferredTransport'], 'JSONRPC');
  });

  test('A2A-Version: tidak ada / 1.0 diterima; 2.0 dan rusak ditolak -32600',
      () async {
    final server = A2aHttpServer(
      handler: (text, {String? taskId}) async => 'ok',
      port: 0,
    );
    await server.serve();
    addTearDown(server.close);
    final base = 'http://127.0.0.1:${server.boundPort}';
    final payload = rpc('tasks/list', {});

    final noHeader = jsonDecode(await post(base, payload)) as Map<String, dynamic>;
    expect(noHeader.containsKey('result'), isTrue);

    final v1 = jsonDecode(await post(base, payload,
        headers: {'A2A-Version': '1.0'})) as Map<String, dynamic>;
    expect(v1.containsKey('result'), isTrue);

    final v2 = jsonDecode(await post(base, payload,
        headers: {'A2A-Version': '2.0'})) as Map<String, dynamic>;
    expect((v2['error'] as Map)['code'], -32600);

    final broken = jsonDecode(await post(base, payload,
        headers: {'A2A-Version': 'satu'})) as Map<String, dynamic>;
    expect((broken['error'] as Map)['code'], -32600);
  });

  test('tasks/list: urutan desc, artifacts disembunyikan default, '
      'paginasi nextPageToken, filter contextId dan status', () async {
    final server = A2aHttpServer(
      handler: (text, {String? taskId}) async => 'BALASAN: $text',
      port: 0,
    );
    await server.serve();
    addTearDown(server.close);
    final base = 'http://127.0.0.1:${server.boundPort}';

    for (var i = 1; i <= 3; i++) {
      final resp = jsonDecode(await post(base,
          rpc('message/send', sendParams('pesan $i')))) as Map<String, dynamic>;
      expect((resp['result'] as Map)['status'], isNotNull);
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    final page1 =
        jsonDecode(await post(base, rpc('tasks/list', {'pageSize': 2})))
            as Map<String, dynamic>;
    final result1 = page1['result'] as Map<String, dynamic>;
    expect(result1['totalSize'], 3);
    expect(result1['pageSize'], 2);
    expect(result1['nextPageToken'], isNotEmpty);
    final tasks1 = result1['tasks'] as List;
    expect(tasks1.length, 2);
    expect(
      ((tasks1.first as Map)['status'] as Map)['timestamp'],
      isNotNull,
    );
    expect(tasks1.first, isNot(contains('artifacts')));

    final token = result1['nextPageToken'].toString();
    final page2 = jsonDecode(await post(
        base, rpc('tasks/list', {'pageSize': 2, 'pageToken': token})))
        as Map<String, dynamic>;
    final result2 = page2['result'] as Map<String, dynamic>;
    expect((result2['tasks'] as List).length, 1);
    expect(result2['nextPageToken'], '');

    final withArtifacts = jsonDecode(await post(base,
        rpc('tasks/list', {'pageSize': 1, 'includeArtifacts': true})))
        as Map<String, dynamic>;
    final firstTask = ((withArtifacts['result']
        as Map)['tasks'] as List).first as Map;
    expect(firstTask['artifacts'], isNotNull);

    final badToken = jsonDecode(await post(
        base, rpc('tasks/list', {'pageToken': 'bukan-angka'})))
        as Map<String, dynamic>;
    expect((badToken['error'] as Map)['code'], -32602);
  });

  test('tasks/list: filter contextId dan status', () async {
    final server = A2aHttpServer(
      handler: (text, {String? taskId}) async => 'BALASAN: $text',
      port: 0,
    );
    await server.serve();
    addTearDown(server.close);
    final base = 'http://127.0.0.1:${server.boundPort}';

    final resp = jsonDecode(await post(base, rpc('message/send', sendParams(
        'satu', extra: {'contextId': 'ctx-a'})))) as Map<String, dynamic>;
    final taskId = (resp['result'] as Map)['id'] as String;
    await post(base, rpc('message/send', sendParams('dua',
        extra: {'contextId': 'ctx-b'})));

    final byContext = jsonDecode(await post(
        base, rpc('tasks/list', {'contextId': 'ctx-a'})))
        as Map<String, dynamic>;
    final tasks = ((byContext['result'] as Map)['tasks'] as List)
        .cast<Map>()
        .toList();
    expect(tasks.length, 1);
    expect(tasks.first['id'], taskId);
    expect(tasks.first['contextId'], 'ctx-a');

    final byStatus = jsonDecode(await post(
        base, rpc('tasks/list', {'status': 'completed'})))
        as Map<String, dynamic>;
    expect(((byStatus['result'] as Map)['tasks'] as List).length, 2);

    final noMatch = jsonDecode(await post(
        base, rpc('tasks/list', {'status': 'working'})))
        as Map<String, dynamic>;
    expect(((noMatch['result'] as Map)['tasks'] as List), isEmpty);
  });

  test('tasks/get saat handler berjalan memperlihatkan state working',
      () async {
    final gate = Completer<void>();
    final server = A2aHttpServer(
      handler: (text, {String? taskId}) async {
        await gate.future;
        return 'selesai';
      },
      port: 0,
    );
    await server.serve();
    addTearDown(server.close);
    final base = 'http://127.0.0.1:${server.boundPort}';

    final sendFuture = post(base, rpc('message/send', sendParams('lambat')));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final listResp = jsonDecode(
        await post(base, rpc('tasks/list', {'status': 'working'})))
        as Map<String, dynamic>;
    final working = ((listResp['result'] as Map)['tasks'] as List)
        .cast<Map>()
        .toList();
    expect(working.length, 1);
    final taskId = working.first['id'] as String;

    final getResp = jsonDecode(await post(base,
        rpc('tasks/get', {'id': taskId}))) as Map<String, dynamic>;
    expect(((getResp['result'] as Map)['status'] as Map)['state'], 'working');

    gate.complete();
    final send = jsonDecode(await sendFuture) as Map<String, dynamic>;
    expect(((send['result'] as Map)['status'] as Map)['state'], 'completed');
  });

  test('tasks/cancel: task terminal -32002, task tak dikenal -32001',
      () async {
    final server = A2aHttpServer(
      handler: (text, {String? taskId}) async => 'ok',
      port: 0,
    );
    await server.serve();
    addTearDown(server.close);
    final base = 'http://127.0.0.1:${server.boundPort}';

    final send = jsonDecode(await post(base,
        rpc('message/send', sendParams('cepat')))) as Map<String, dynamic>;
    final taskId = (send['result'] as Map)['id'] as String;

    final terminal = jsonDecode(await post(base,
        rpc('tasks/cancel', {'id': taskId}))) as Map<String, dynamic>;
    expect((terminal['error'] as Map)['code'], -32002);

    final unknown = jsonDecode(await post(base,
        rpc('tasks/cancel', {'id': 'task-tidak-ada'})))
        as Map<String, dynamic>;
    expect((unknown['error'] as Map)['code'], -32001);
  });

  test('tasks/cancel in-flight: state canceled dan hasil handler dibuang',
      () async {
    final gate = Completer<String>();
    final server = A2aHttpServer(
      handler: (text, {String? taskId}) async {
        return gate.future;
      },
      port: 0,
    );
    await server.serve();
    addTearDown(server.close);
    final base = 'http://127.0.0.1:${server.boundPort}';

    final sendFuture = post(base, rpc('message/send', sendParams('panjang')));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final listResp = jsonDecode(
        await post(base, rpc('tasks/list', {'status': 'working'})))
        as Map<String, dynamic>;
    final taskId =
        (((listResp['result'] as Map)['tasks'] as List).first as Map)['id']
            as String;

    final cancel = jsonDecode(await post(base,
        rpc('tasks/cancel', {'id': taskId}))) as Map<String, dynamic>;
    expect(((cancel['result'] as Map)['status'] as Map)['state'], 'canceled');

    final send = jsonDecode(await sendFuture) as Map<String, dynamic>;
    expect(((send['result'] as Map)['status'] as Map)['state'], 'canceled');
    final noteParts = (((send['result'] as Map)['artifacts'] as List).first
        as Map)['parts'] as List;
    expect((noteParts.first as Map)['text'], contains('dibatalkan'));

    final getResp = jsonDecode(await post(base,
        rpc('tasks/get', {'id': taskId}))) as Map<String, dynamic>;
    expect(((getResp['result'] as Map)['status'] as Map)['state'], 'canceled');

    final cancelAgain = jsonDecode(await post(base,
        rpc('tasks/cancel', {'id': taskId}))) as Map<String, dynamic>;
    expect((cancelAgain['error'] as Map)['code'], -32002);

    gate.complete('hasil terlambat');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final after = jsonDecode(await post(base,
        rpc('tasks/get', {'id': taskId}))) as Map<String, dynamic>;
    expect(((after['result'] as Map)['status'] as Map)['state'], 'canceled');
  });

  test('tasks/resubscribe: task tak dikenal -32001, terminal -32004',
      () async {
    final server = A2aHttpServer(
      handler: (text, {String? taskId}) async => 'ok',
      port: 0,
    );
    await server.serve();
    addTearDown(server.close);
    final base = 'http://127.0.0.1:${server.boundPort}';

    final (unknownRaw, _) = await postSse(base,
        rpc('tasks/resubscribe', {'id': 'task-tidak-ada'}));
    final unknown = jsonDecode(unknownRaw) as Map<String, dynamic>;
    expect((unknown['error'] as Map)['code'], -32001);

    final send = jsonDecode(await post(base,
        rpc('message/send', sendParams('cepat')))) as Map<String, dynamic>;
    final taskId = (send['result'] as Map)['id'] as String;
    final (terminalRaw, _) = await postSse(base,
        rpc('tasks/resubscribe', {'id': taskId}));
    final terminal = jsonDecode(terminalRaw) as Map<String, dynamic>;
    expect((terminal['error'] as Map)['code'], -32004);
  });

  test('tasks/resubscribe in-flight: event pertama objek Task working, '
      'lalu event terminal', () async {
    final gate = Completer<void>();
    final server = A2aHttpServer(
      handler: (text, {String? taskId}) async {
        await gate.future;
        return 'selesai';
      },
      port: 0,
    );
    await server.serve();
    addTearDown(server.close);
    final base = 'http://127.0.0.1:${server.boundPort}';

    final streamParams = sendParams('aliran');
    final sendFuture = postSse(base, rpc('message/stream', streamParams));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final listResp = jsonDecode(
        await post(base, rpc('tasks/list', {'status': 'working'})))
        as Map<String, dynamic>;
    final taskId =
        (((listResp['result'] as Map)['tasks'] as List).first as Map)['id']
            as String;

    final resubFuture =
        postSse(base, rpc('tasks/resubscribe', {'id': taskId}));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    gate.complete();
    final (resubRaw, resubEvents) = await resubFuture;
    expect(resubRaw, contains('data: '));
    final first = jsonDecode(resubEvents.first) as Map<String, dynamic>;
    expect(first['result'], isA<Map>());
    expect(
      (((first['result'] as Map)['status']) as Map)['state'],
      anyOf('working', 'submitted'),
    );
    final last =
        jsonDecode(resubEvents.last) as Map<String, dynamic>;
    expect((((last['result'] as Map)['status']) as Map)['state'], 'completed');

    final (sendRaw, sendEvents) = await sendFuture;
    expect(sendEvents, isNotEmpty);
    final finalEvent = jsonDecode(sendEvents.last) as Map<String, dynamic>;
    expect(
      (((finalEvent['result'] as Map)['status']) as Map)['state'],
      'completed',
    );
  });

  test('tasks/resubscribe tanpa Accept SSE -32602; message/stream cancel '
      'memancarkan state canceled', () async {
    final gate = Completer<void>();
    final server = A2aHttpServer(
      handler: (text, {String? taskId}) async {
        await gate.future;
        return 'selesai';
      },
      port: 0,
    );
    await server.serve();
    addTearDown(server.close);
    final base = 'http://127.0.0.1:${server.boundPort}';

    final noSse = jsonDecode(await post(base,
        rpc('tasks/resubscribe', {'id': 'x'}))) as Map<String, dynamic>;
    expect((noSse['error'] as Map)['code'], -32602);

    final streamParams = sendParams('aliran-batal');
    final sendFuture = postSse(base, rpc('message/stream', streamParams));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final listResp = jsonDecode(
        await post(base, rpc('tasks/list', {'status': 'working'})))
        as Map<String, dynamic>;
    final taskId =
        (((listResp['result'] as Map)['tasks'] as List).first as Map)['id']
            as String;

    final cancel = jsonDecode(await post(base,
        rpc('tasks/cancel', {'id': taskId}))) as Map<String, dynamic>;
    expect(((cancel['result'] as Map)['status'] as Map)['state'], 'canceled');

    final (sendRaw, sendEvents) = await sendFuture;
    expect(sendRaw, contains('canceled'));
    final finalEvent = jsonDecode(sendEvents.last) as Map<String, dynamic>;
    expect(
      (((finalEvent['result'] as Map)['status']) as Map)['state'],
      'canceled',
    );
  });

  test('message/stream memancarkan teks non-ASCII utuh sampai event '
      'terminal completed (regresi charset latin1)', () async {
    final server = A2aHttpServer(
      handler: (text, {String? taskId}) async => 'Jawaban — untuk "$text" ✓',
      port: 0,
    );
    await server.serve();
    addTearDown(server.close);
    final base = 'http://127.0.0.1:${server.boundPort}';

    final (raw, events) = await postSse(
      base,
      rpc('message/stream', sendParams('pertanyaan — dengan tanda hubung')),
    );
    final finalEvent = jsonDecode(events.last) as Map<String, dynamic>;
    expect(
      (((finalEvent['result'] as Map)['status']) as Map)['state'],
      'completed',
    );
    final artifactEvent = events
        .map(jsonDecode)
        .map((e) => (e as Map)['result'] as Map?)
        .firstWhere((r) => r?['kind'] == 'artifact-update')!;
    final parts =
        (((artifactEvent['artifact'] as Map)['parts'] as List).first as Map);
    expect(parts['text'], 'Jawaban — untuk "pertanyaan — dengan tanda hubung" ✓');
    expect(raw.contains('koneksi klien terputus'), isFalse);
  });
}
