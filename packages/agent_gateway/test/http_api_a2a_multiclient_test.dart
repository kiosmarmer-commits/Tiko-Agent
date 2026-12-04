import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// A2A per-client auth (docs/27): setiap API key klien mendapat identitas
/// sendiri — task A2A di-isolasi per klien (tasks/get/list/cancel/
/// resubscribe tidak bocor lintas klien) dan sesi obrolan diberi namespace
/// per klien. Klien default (Bearer token utama) mempertahankan perilaku
/// lama (`a2a:<context>`).
void main() {
  late HttpApiServer server;
  final captured = <String, String>{}; // bearer → sessionKey

  HttpApiServer build() => HttpApiServer(
        onMessage: (msg) async {
          captured[msg.sessionKey] = msg.userKey;
          return 'echo:${msg.text}';
        },
        authToken: 'manager-token-0123456789abcdef',
        apiKeys: parseApiKeysSpec('key-alpha:admin;key-beta:admin'),
        apiClientIds: parseApiClientIds(
            'key-alpha:admin:client-a;key-beta:admin:client-b'),
        port: 0,
      );

  setUp(() async {
    captured.clear();
    server = build();
    await server.start();
  });

  tearDown(() async {
    await server.stop();
  });

  Future<Map<String, dynamic>> rpc(
    String bearer,
    String method, [
    Object? params,
  ]) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('http://127.0.0.1:${server.boundPort}/v1/a2a');
      final request = await client.openUrl('POST', uri);
      request.headers.set('content-type', 'application/json');
      request.headers.set('authorization', 'Bearer $bearer');
      request.add(utf8.encode(jsonEncode({
        'jsonrpc': '2.0',
        'id': 'rpc-1',
        'method': method,
        if (params != null) 'params': params,
      })));
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      return jsonDecode(text) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  Future<String> sendTask(String bearer, String context) async {
    final res = await rpc(bearer, 'message/send', {
      'message': {
        'role': 'user',
        'parts': [
          {'kind': 'text', 'text': 'halo'},
        ],
        'contextId': context,
      },
    });
    final task = res['result'] as Map<String, dynamic>;
    expect(task['status']['state'], 'completed');
    return task['id'] as String;
  }

  test('parseApiKeysSpec tetap menerima format 2-segmen dan abaikan 3-segmen role', () {
    expect(
      parseApiKeysSpec('k1:admin;k2:viewer:klien-x'),
      {'k1': 'admin', 'k2': 'viewer'},
    );
  });

  test('parseApiClientIds mengekstrak segmen ketiga', () {
    expect(
      parseApiClientIds('k1:admin:alpha;k2:viewer;k3:operator:beta:ops'),
      {'k1': 'alpha', 'k3': 'beta:ops'},
    );
  });

  test('sesi message/send di-namespace per klien', () async {
    await sendTask('key-alpha', 'ctx-1');
    await sendTask('key-beta', 'ctx-1');
    await sendTask('manager-token-0123456789abcdef', 'ctx-1');
    expect(captured.keys, containsAll([
      'a2a:client-a:ctx-1',
      'a2a:client-b:ctx-1',
      'a2a:ctx-1',
    ]));
    expect(captured['a2a:client-a:ctx-1'], 'a2a:client-a');
    expect(captured['a2a:ctx-1'], 'a2a');
  });

  test('tasks/list hanya menampilkan task klien sendiri', () async {
    final idA = await sendTask('key-alpha', 'ctx-a');
    final idB = await sendTask('key-beta', 'ctx-b');

    final listA = await rpc('key-alpha', 'tasks/list', {});
    final tasksA = (listA['result']['tasks'] as List)
        .map((t) => t['id'] as String)
        .toList();
    expect(tasksA, contains(idA));
    expect(tasksA, isNot(contains(idB)));

    final listB = await rpc('key-beta', 'tasks/list', {});
    final tasksB = (listB['result']['tasks'] as List)
        .map((t) => t['id'] as String)
        .toList();
    expect(tasksB, contains(idB));
    expect(tasksB, isNot(contains(idA)));
  });

  test('tasks/get task klien lain → -32001 tanpa bocor keberadaan', () async {
    final idB = await sendTask('key-beta', 'ctx-b');
    final res = await rpc('key-alpha', 'tasks/get', {'id': idB});
    expect(res['error']['code'], -32001);
    expect(res['error']['message'], contains('Task not found'));
  });

  test('tasks/get task sendiri tetap bisa', () async {
    final idA = await sendTask('key-alpha', 'ctx-a');
    final res = await rpc('key-alpha', 'tasks/get', {'id': idA});
    expect(res['result']['id'], idA);
  });

  test('tasks/cancel task klien lain → -32001', () async {
    final idB = await sendTask('key-beta', 'ctx-b');
    final res = await rpc('key-alpha', 'tasks/cancel', {'id': idB});
    expect(res['error']['code'], -32001);
  });

  test('API key tanpa segmen client mendapat id deterministik terpisah', () async {
    final serverAnon = HttpApiServer(
      onMessage: (msg) async {
        captured[msg.sessionKey] = msg.userKey;
        return 'ok';
      },
      authToken: 'manager-token-0123456789abcdef',
      apiKeys: parseApiKeysSpec('key-one:admin;key-two:admin'),
      port: 0,
    );
    await serverAnon.start();
    try {
      Future<String> send(String bearer) async {
        final client = HttpClient();
        try {
          final uri = Uri.parse(
              'http://127.0.0.1:${serverAnon.boundPort}/v1/a2a');
          final request = await client.openUrl('POST', uri);
          request.headers.set('content-type', 'application/json');
          request.headers.set('authorization', 'Bearer $bearer');
          request.add(utf8.encode(jsonEncode({
            'jsonrpc': '2.0',
            'id': 'rpc-1',
            'method': 'message/send',
            'params': {
              'message': {
                'role': 'user',
                'parts': [
                  {'kind': 'text', 'text': 'hi'},
                ],
                'contextId': 'shared-ctx',
              },
            },
          })));
          final response = await request.close();
          await response.transform(utf8.decoder).drain();
        } finally {
          client.close(force: true);
        }
        return bearer;
      }

      await send('key-one');
      await send('key-two');
      // Dua key tanpa id eksplisit tetap di-isolasi (id deterministik per key).
      final anonKeys = captured.keys
          .where((k) => k.startsWith('a2a:key-') && k.endsWith(':shared-ctx'))
          .toList();
      expect(anonKeys.length, 2);
      expect(anonKeys.toSet().length, 2);
    } finally {
      await serverAnon.stop();
    }
  });
}
