import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// Test binding HTTP+JSON/REST (A2A v1.0) pada [A2aHttpServer]: routes
/// tanpa prefix `/v1`, respons `application/a2a+json`, error google.rpc
/// Status, extensions enforcement, dan CRUD push notification config.
/// Semua deterministik: loopback nyata, tanpa jaringan eksternal.
/// SsrfGuard permissive untuk test: target push loopback nyata.
class _PermissiveSsrf extends SsrfGuard {
  @override
  Future<String?> checkUrl(String url) async => null;
}

void main() {
  Future<(A2aHttpServer, HttpClient)> start({
    Future<String> Function(String text, {String? taskId})? handler,
    List<A2aExtension> extensions = const [],
  }) async {
    final server = A2aHttpServer(
      handler: handler ?? (text, {String? taskId}) async => 'balasan:$text',
      port: 0,
      supportedExtensions: extensions,
      ssrf: _PermissiveSsrf(),
    );
    await server.serve();
    return (server, HttpClient());
  }

  Future<({int status, String contentType, dynamic body})> rest(
    HttpClient client,
    String base,
    String path, {
    String method = 'GET',
    Object? payload,
    Map<String, String> headers = const {},
    String contentType = 'application/a2a+json',
  }) async {
    final uri = Uri.parse('$base$path');
    final request = await client.openUrl(method, uri);
    if (payload != null) {
      request.headers.set(HttpHeaders.contentTypeHeader, contentType);
      request.headers.set(
          HttpHeaders.acceptHeader, headers['accept'] ?? 'application/a2a+json');
    }
    headers.forEach(request.headers.set);
    if (payload != null) request.write(jsonEncode(payload));
    final response = await request.close();
    final text = await utf8.decoder.bind(response).join();
    return (
      status: response.statusCode,
      contentType: response.headers.value(HttpHeaders.contentTypeHeader) ?? '',
      body: text.isEmpty ? null : jsonDecode(text),
    );
  }

  Map<String, dynamic> restMessage(String text, {String? taskId}) => {
        'message': {
          'role': 'user',
          'kind': 'message',
          'messageId': 'm-$text',
          'parts': [
            {'kind': 'text', 'text': text},
          ],
          if (taskId != null) 'taskId': taskId,
        },
      };

  test('agent card memuat supportedInterfaces JSONRPC + HTTP+JSON', () async {
    final (server, client) = await start();
    try {
      final response = await client
          .getUrl(Uri.parse(
              'http://127.0.0.1:${server.boundPort}/.well-known/agent-card.json'))
          .then((req) => req.close());
      final card = jsonDecode(
          await utf8.decoder.bind(response).join()) as Map<String, dynamic>;
      final interfaces = card['supportedInterfaces'] as List;
      final bindings =
          interfaces.map((i) => (i as Map)['protocolBinding']).toSet();
      expect(bindings, containsAll(['JSONRPC', 'HTTP+JSON']));
    } finally {
      await server.close();
      client.close();
    }
  });

  test('POST /message:send -> 200 application/a2a+json, task completed',
      () async {
    final (server, client) = await start();
    try {
      final base = 'http://127.0.0.1:${server.boundPort}';
      final resp = await rest(
        client,
        base,
        '/message:send',
        method: 'POST',
        payload: restMessage('hai'),
      );
      expect(resp.status, 200);
      expect(resp.contentType, startsWith('application/a2a+json'));
      final task = resp.body as Map<String, dynamic>;
      expect(task['kind'], 'task');
      expect(task['status']['state'], 'completed');
      final artifact = (task['artifacts'] as List).first as Map;
      expect(
        ((artifact['parts'] as List).first as Map)['text'],
        'balasan:hai',
      );
    } finally {
      await server.close();
      client.close();
    }
  });

  test('POST /message:send dengan content-type salah -> 400', () async {
    final (server, client) = await start();
    try {
      final base = 'http://127.0.0.1:${server.boundPort}';
      final resp = await rest(
        client,
        base,
        '/message:send',
        method: 'POST',
        payload: restMessage('hai'),
        contentType: 'text/plain',
      );
      expect(resp.status, 400);
      final err = resp.body['error'] as Map<String, dynamic>;
      expect(err['status'], 'INVALID_ARGUMENT');
      final info = (err['details'] as List).first as Map<String, dynamic>;
      expect(info['reason'], 'CONTENT_TYPE_NOT_SUPPORTED');
      expect(info['domain'], 'a2a-protocol.org');
    } finally {
      await server.close();
      client.close();
    }
  });

  test('GET /tasks/{id} + 404 google.rpc untuk task tak dikenal', () async {
    final (server, client) = await start();
    try {
      final base = 'http://127.0.0.1:${server.boundPort}';
      final sent = await rest(
        client,
        base,
        '/message:send',
        method: 'POST',
        payload: restMessage('hai', taskId: 't-1'),
      );
      expect(sent.status, 200);

      final got = await rest(client, base, '/tasks/t-1');
      expect(got.status, 200);
      expect(got.body['id'], 't-1');
      expect(got.body['status']['state'], 'completed');

      final missing = await rest(client, base, '/tasks/t-unknown');
      expect(missing.status, 404);
      final err = missing.body['error'] as Map<String, dynamic>;
      expect(err['code'], 404);
      expect(err['status'], 'NOT_FOUND');
      expect(
        ((err['details'] as List).first as Map)['reason'],
        'TASK_NOT_FOUND',
      );
    } finally {
      await server.close();
      client.close();
    }
  });

  test('GET /tasks: list, filter status, paginasi pageToken', () async {
    final (server, client) = await start();
    try {
      final base = 'http://127.0.0.1:${server.boundPort}';
      await rest(client, base, '/message:send', method: 'POST',
          payload: restMessage('a'));
      await rest(client, base, '/message:send', method: 'POST',
          payload: restMessage('b'));

      final all = await rest(client, base, '/tasks');
      expect(all.status, 200);
      expect((all.body['tasks'] as List).length, 2);
      expect(all.body['totalSize'], 2);
      expect(all.body['nextPageToken'], '');

      final page = await rest(client, base, '/tasks?pageSize=1');
      expect((page.body['tasks'] as List).length, 1);
      expect(page.body['pageSize'], 1);
      expect(page.body['nextPageToken'], isNot(''));

      final second = await rest(
        client,
        base,
        '/tasks?pageSize=1&pageToken=${page.body['nextPageToken']}',
      );
      expect((second.body['tasks'] as List).length, 1);

      final filtered = await rest(
        client,
        base,
        '/tasks?status=completed&includeArtifacts=true',
      );
      expect((filtered.body['tasks'] as List).length, 2);
      expect(
        ((filtered.body['tasks'] as List).first as Map)['artifacts'],
        isNotNull,
      );

      final bad = await rest(client, base, '/tasks?pageToken=x');
      expect(bad.status, 400);
    } finally {
      await server.close();
      client.close();
    }
  });

  test('POST /tasks/{id}:cancel -> canceled; terminal -> TASK_NOT_CANCELABLE',
      () async {
    final gate = Completer<void>();
    final (server, client) = await start(
      handler: (text, {String? taskId}) async {
        await gate.future;
        return 'selesai:$text';
      },
    );
    try {
      final base = 'http://127.0.0.1:${server.boundPort}';

      final send = rest(
        client,
        base,
        '/message:send',
        method: 'POST',
        payload: restMessage('lambat'),
      );

      String? taskId;
      for (var i = 0; i < 100; i++) {
        final list = await rest(client, base, '/tasks');
        final tasks = (list.body['tasks'] as List).cast<Map>();
        if (tasks.isNotEmpty) {
          taskId = tasks.first['id'] as String;
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(taskId, isNotNull);

      final cancel = await rest(
        client,
        base,
        '/tasks/$taskId:cancel',
        method: 'POST',
        payload: <String, dynamic>{},
      );
      expect(cancel.status, 200);
      expect(cancel.body['status']['state'], 'canceled');

      gate.complete();
      final done = await send;
      final task = done.body as Map<String, dynamic>;
      expect(task['status']['state'], 'canceled');

      final again = await rest(
        client,
        base,
        '/tasks/$taskId:cancel',
        method: 'POST',
        payload: <String, dynamic>{},
      );
      expect(again.status, 400);
      final err = again.body['error'] as Map<String, dynamic>;
      expect(err['status'], 'FAILED_PRECONDITION');
      expect(
        ((err['details'] as List).first as Map)['reason'],
        'TASK_NOT_CANCELABLE',
      );
    } finally {
      if (!gate.isCompleted) gate.complete();
      await server.close();
      client.close();
    }
  });

  test('POST /message:stream -> SSE StreamResponse mentah tanpa envelope',
      () async {
    final (server, client) = await start();
    try {
      final base = 'http://127.0.0.1:${server.boundPort}';
      final request = await client.openUrl(
        'POST',
        Uri.parse('$base/message:stream'),
      );
      request.headers
          .set(HttpHeaders.contentTypeHeader, 'application/a2a+json');
      request.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
      request.write(jsonEncode(restMessage('hai')));
      final response = await request.close();
      expect(response.statusCode, 200);
      expect(
        response.headers.contentType.toString(),
        startsWith('text/event-stream'),
      );
      final raw = await utf8.decoder.bind(response).join();
      final events = raw
          .split('\n\n')
          .where((chunk) => chunk.startsWith('data: '))
          .map((chunk) => chunk.substring('data: '.length).trim())
          .map((chunk) => jsonDecode(chunk) as Map<String, dynamic>)
          .toList();
      expect(events, isNotEmpty);
      for (final ev in events) {
        expect(ev.containsKey('jsonrpc'), isFalse,
            reason: 'REST SSE tidak boleh membungkus envelope JSON-RPC');
      }
      final states = events
          .where((ev) => ev['kind'] == 'status-update')
          .map((ev) => ev['status']['state'])
          .toList();
      expect(states.first, 'submitted');
      expect(states.last, 'completed');
      final artifact = events
          .firstWhere((ev) => ev['kind'] == 'artifact-update')['artifact']
          as Map;
      expect(
        ((artifact['parts'] as List).first as Map)['text'],
        'balasan:hai',
      );
    } finally {
      await server.close();
      client.close();
    }
  });

  test('message:stream tanpa Accept SSE -> 400', () async {
    final (server, client) = await start();
    try {
      final base = 'http://127.0.0.1:${server.boundPort}';
      final resp = await rest(
        client,
        base,
        '/message:stream',
        method: 'POST',
        payload: restMessage('hai'),
      );
      expect(resp.status, 400);
    } finally {
      await server.close();
      client.close();
    }
  });

  test('A2A-Version 2.0 di route REST -> 400 VERSION_NOT_SUPPORTED', () async {
    final (server, client) = await start();
    try {
      final base = 'http://127.0.0.1:${server.boundPort}';
      final resp = await rest(
        client,
        base,
        '/message:send',
        method: 'POST',
        payload: restMessage('hai'),
        headers: {'A2A-Version': '2.0'},
      );
      expect(resp.status, 400);
      final info = ((resp.body['error']['details'] as List).first
          as Map<String, dynamic>);
      expect(info['reason'], 'VERSION_NOT_SUPPORTED');
    } finally {
      await server.close();
      client.close();
    }
  });

  test('extension required: tanpa header ditolak, dengan header diterima',
      () async {
    final ext = const A2aExtension(
      uri: 'https://example.org/ext-x',
      description: 'uji',
      required: true,
    );
    final (server, client) = await start(extensions: [ext]);
    try {
      final base = 'http://127.0.0.1:${server.boundPort}';

      final missing = await rest(
        client,
        base,
        '/message:send',
        method: 'POST',
        payload: restMessage('hai'),
      );
      expect(missing.status, 400);
      final info = ((missing.body['error']['details'] as List).first
          as Map<String, dynamic>);
      expect(info['reason'], 'EXTENSION_SUPPORT_REQUIRED');

      final declared = await rest(
        client,
        base,
        '/message:send',
        method: 'POST',
        payload: restMessage('hai'),
        headers: {'A2A-Extensions': 'https://example.org/ext-x'},
      );
      expect(declared.status, 200);
    } finally {
      await server.close();
      client.close();
    }
  });

  test('extension required: JSON-RPC tanpa header -> -32008', () async {
    final ext = const A2aExtension(uri: 'https://example.org/ext-x', required: true);
    final (server, client) = await start(extensions: [ext]);
    try {
      final base = 'http://127.0.0.1:${server.boundPort}';
      final response = await HttpClient().postUrl(Uri.parse(base)).then(
          (req) async {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'message/send',
          'params': restMessage('hai'),
        }));
        return req.close();
      });
      final body = jsonDecode(await utf8.decoder.bind(response).join())
          as Map<String, dynamic>;
      expect(body['error']['code'], -32008);
    } finally {
      await server.close();
      client.close();
    }
  });

  test('CRUD push notification config + config terdaftar ikut dibakar',
      () async {
    final pushReceived = <Map<String, dynamic>>[];
    late HttpServer pushTarget;
    pushTarget = await HttpServer.bind('127.0.0.1', 0);
    pushTarget.listen((req) async {
      final body = jsonDecode(await utf8.decoder.bind(req).join())
          as Map<String, dynamic>;
      pushReceived.add(body);
      req.response.statusCode = 200;
      await req.response.close();
    });

    final (server, client) = await start();
    try {
      final base = 'http://127.0.0.1:${server.boundPort}';
      await rest(client, base, '/message:send', method: 'POST',
          payload: restMessage('hai', taskId: 't-push'));

      final created = await rest(
        client,
        base,
        '/tasks/t-push/pushNotificationConfigs',
        method: 'POST',
        payload: {
          'url': 'http://127.0.0.1:${pushTarget.port}/callback',
          'token': 'rahasia',
        },
      );
      expect(created.status, 200);
      final configId = created.body['id'] as String;
      expect(configId, isNotEmpty);

      final listed = await rest(
        client,
        base,
        '/tasks/t-push/pushNotificationConfigs',
      );
      expect((listed.body['configs'] as List).length, 1);
      expect(listed.body['nextPageToken'], '');

      final got = await rest(
        client,
        base,
        '/tasks/t-push/pushNotificationConfigs/$configId',
      );
      expect(got.status, 200);
      expect(got.body['id'], configId);

      final before = pushReceived.length;
      await rest(client, base, '/message:send', method: 'POST',
          payload: restMessage('lagi', taskId: 't-push'));
      final fired = pushReceived.skip(before).toList();
      expect(fired, isNotEmpty);
      expect(fired.any((p) => p['taskId'] == 't-push'), isTrue);

      final deleted = await rest(
        client,
        base,
        '/tasks/t-push/pushNotificationConfigs/$configId',
        method: 'DELETE',
      );
      expect(deleted.status, 204);

      final afterDelete = await rest(
        client,
        base,
        '/tasks/t-push/pushNotificationConfigs/$configId',
      );
      expect(afterDelete.status, 404);
      expect(
        ((afterDelete.body['error']['details'] as List).first as Map)['reason'],
        'PUSH_NOTIFICATION_CONFIG_NOT_FOUND',
      );
    } finally {
      await pushTarget.close(force: true);
      await server.close();
      client.close();
    }
  });
}
