import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

void main() {
  late HttpApiServer server;
  late Map<String, Map<String, dynamic>> tasks;

  setUp(() async {
    tasks = <String, Map<String, dynamic>>{};
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      taskMutator: (action, id, body) async {
        if (action == 'add') {
          final taskId = 'kb-${tasks.length + 1}';
          final task = {
            'id': taskId,
            'title': (body['title'] as String).trim(),
            'state': 'backlog',
            'created_by': body['created_by'] ?? 'gui',
            'claimed_by': '',
            'result': '',
          };
          tasks[taskId] = task;
          return task;
        }
        if (id == null) return null;
        if (action == 'delete') {
          return {'deleted': tasks.remove(id) != null};
        }
        final task = tasks[id];
        if (task == null) return null;
        if (action == 'claim' && task['state'] == 'backlog') {
          task['state'] = 'doing';
          task['claimed_by'] = body['claimer'] ?? 'gui';
          return task;
        }
        if (action == 'complete' && task['state'] == 'doing') {
          task['state'] = 'done';
          task['result'] = body['result'] ?? '';
          return task;
        }
        if (action == 'fail' && task['state'] == 'doing') {
          task['state'] = 'failed';
          task['result'] = body['result'] ?? '';
          return task;
        }
        return null;
      },
    );
    await server.start();
  });

  tearDown(() async {
    await server.stop();
  });

  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Object? body,
  }) async {
    final client = HttpClient();
    try {
      final req = await client.openUrl(
        method,
        Uri.parse('http://127.0.0.1:${server.boundPort}$path'),
      );
      req.headers.set('authorization', 'Bearer manager-token-0123456789abcdef');
      req.headers.set('content-type', 'application/json');
      if (body != null) req.add(utf8.encode(jsonEncode(body)));
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      return {'status': res.statusCode, 'body': jsonDecode(text)};
    } finally {
      client.close(force: true);
    }
  }

  test('Kanban REST mendukung lifecycle add/claim/complete/delete', () async {
    final added = await request(
      'POST',
      '/v1/tasks',
      body: {'title': '  tugas A  '},
    );
    expect(added['status'], 201);
    expect(added['body']['task']['title'], 'tugas A');
    final id = added['body']['task']['id'] as String;

    final claimed = await request('POST', '/v1/tasks/$id/claim', body: {});
    expect(claimed['status'], 200);
    expect(claimed['body']['task']['state'], 'doing');

    final completed = await request(
      'POST',
      '/v1/tasks/$id/complete',
      body: {'result': 'selesai'},
    );
    expect(completed['status'], 200);
    expect(completed['body']['task']['result'], 'selesai');

    final invalid = await request('POST', '/v1/tasks/$id/fail', body: {});
    expect(invalid['status'], 409);

    final deleted = await request('DELETE', '/v1/tasks/$id');
    expect(deleted['status'], 200);
    expect(deleted['body']['ok'], isTrue);
    final missing = await request('DELETE', '/v1/tasks/$id');
    expect(missing['status'], 404);
  });

  test('Kanban REST menolak body dan path tidak valid', () async {
    final invalidTitle = await request(
      'POST',
      '/v1/tasks',
      body: {'title': ' '},
    );
    expect(invalidTitle['status'], 400);
    final invalidBody = await request(
      'POST',
      '/v1/tasks',
      body: 'bukan-object',
    );
    expect(invalidBody['status'], 400);
    final invalidCreator = await request(
      'POST',
      '/v1/tasks',
      body: {'title': 'tugas', 'created_by': 42},
    );
    expect(invalidCreator['status'], 400);
    final invalidPath = await request(
      'POST',
      '/v1/tasks/kb-1/unknown',
      body: {},
    );
    expect(invalidPath['status'], 400);
  });
}
