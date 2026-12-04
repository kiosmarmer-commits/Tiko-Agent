import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// GUI-PH: CRUD tool hooks — GET/POST `/v1/tool-hooks`, PATCH+DELETE
/// `/v1/tool-hooks/<n>` di atas callbacks wiring (paritas SETTINGS-HOOKS).
void main() {
  late HttpApiServer server;
  late Map<String, dynamic> snapshot;
  late Map<String, dynamic>? lastAdded;
  late int? lastUpdatedIndex;
  late int? lastDeletedIndex;

  setUp(() async {
    snapshot = {
      'rules': [
        {
          'phase': 'pre',
          'tool': 'shell',
          'script': 'hooks/deny-rm.sh',
          'timeout_sec': 5,
          'env': {'MODE': 'strict'},
        },
        {
          'phase': 'post',
          'tool': '*',
          'script': 'hooks/observe.sh',
        },
      ],
    };
    lastAdded = null;
    lastUpdatedIndex = null;
    lastDeletedIndex = null;
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      toolHooksSnapshotProvider: () async => snapshot,
      toolHookAddProvider: (body) async {
        lastAdded = body;
        return {'rules': snapshot['rules']};
      },
      toolHookUpdateProvider: (index, body) async {
        lastUpdatedIndex = index;
        lastAdded = body;
        return {'rules': snapshot['rules']};
      },
      toolHookDeleteProvider: (index) async {
        lastDeletedIndex = index;
        return {'rules': snapshot['rules']};
      },
    );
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

  test('GET /v1/tool-hooks mengembalikan snapshot rules', () async {
    final r = await send('GET', '/v1/tool-hooks');
    expect(r['status'], 200);
    expect((r['body']['rules'] as List).length, 2);
    expect((r['body']['rules'] as List).first['phase'], 'pre');
  });

  test('POST /v1/tool-hooks meneruskan aturan', () async {
    final r = await send('POST', '/v1/tool-hooks', body: {
      'phase': 'pre',
      'tool': 'execute_code',
      'script': 'hooks/gate.sh',
      'timeout_sec': 10,
    });
    expect(r['status'], 200);
    expect(r['body']['ok'], isTrue);
    expect(lastAdded?['tool'], 'execute_code');
    expect(lastAdded?['timeout_sec'], 10);
  });

  test('POST /v1/tool-hooks menolak body non-mapping', () async {
    final r = await send('POST', '/v1/tool-hooks', body: ['bukan', 'mapping']);
    expect(r['status'], 400);
    expect(r['body']['code'], 'invalid_request');
  });

  test('PATCH /v1/tool-hooks/0 meneruskan indeks + aturan', () async {
    final r = await send('PATCH', '/v1/tool-hooks/0', body: {
      'phase': 'post',
      'tool': '*',
      'script': 'hooks/new.sh',
    });
    expect(r['status'], 200);
    expect(lastUpdatedIndex, 0);
    expect(lastAdded?['script'], 'hooks/new.sh');
  });

  test('DELETE /v1/tool-hooks/1 meneruskan indeks', () async {
    final r = await send('DELETE', '/v1/tool-hooks/1');
    expect(r['status'], 200);
    expect(lastDeletedIndex, 1);
  });

  test('tanpa auth ditolak 401', () async {
    final r = await send('GET', '/v1/tool-hooks', auth: false);
    expect(r['status'], 401);
  });

  test('provider null: 501 not_implemented untuk semua operasi', () async {
    await server.stop();
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
    );
    await server.start();
    final get = await send('GET', '/v1/tool-hooks');
    expect(get['status'], 501);
    expect(get['body']['code'], 'not_implemented');
    final post = await send('POST', '/v1/tool-hooks', body: {
      'phase': 'pre',
      'tool': 'shell',
      'script': 'x.sh',
    });
    expect(post['status'], 501);
    final patch = await send('PATCH', '/v1/tool-hooks/0', body: {
      'phase': 'pre',
      'tool': 'shell',
      'script': 'x.sh',
    });
    expect(patch['status'], 501);
    final delete = await send('DELETE', '/v1/tool-hooks/0');
    expect(delete['status'], 501);
  });
}
