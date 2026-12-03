import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// MCP config manager endpoints (GUI-P1): GET/POST/DELETE
/// `/v1/mcp/config`, PATCH `/v1/mcp/config/<id>/enabled`, dan POST
/// `/v1/tools/enabled` — 501 bila callback null, 400 body invalid.
void main() {
  late HttpApiServer server;
  late Map<String, dynamic>? lastUpsert;
  late String? lastDeletedId;
  late String? lastToggledId;
  late bool? lastToggledEnabled;
  late String? lastToggledTool;
  late bool? lastToolEnabled;

  setUp(() async {
    lastUpsert = null;
    lastDeletedId = null;
    lastToggledId = null;
    lastToggledEnabled = null;
    lastToggledTool = null;
    lastToolEnabled = null;
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      mcpConfigProvider: () async => {
        'config_path': '/cfg/agent.yaml',
        'restart_required': true,
        'max_servers': 8,
        'servers': [
          {
            'id': 'local-tools',
            'type': 'stdio',
            'command': 'npx',
            'allow': ['read_file'],
            'risk': 'high',
            'enabled': true,
          },
        ],
      },
      mcpConfigWriter: (body) async {
        final id = body['id'] as String? ?? '';
        if (!RegExp(r'^[a-z][a-z0-9_-]{0,31}$').hasMatch(id)) {
          throw ArgumentError('id tidak valid');
        }
        lastUpsert = body;
        return {'ok': true, 'id': id, 'revision': 3};
      },
      mcpConfigDeleter: (id) async {
        lastDeletedId = id;
        return {'ok': true, 'id': id};
      },
      mcpEnabledSetter: (id, enabled) async {
        lastToggledId = id;
        lastToggledEnabled = enabled;
        return {'ok': true, 'id': id, 'enabled': enabled};
      },
      toolEnabledSetter: (tool, enabled) async {
        lastToggledTool = tool;
        lastToolEnabled = enabled;
        return {'ok': true, 'tool': tool, 'disabled': !enabled};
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
  }) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('http://127.0.0.1:${server.boundPort}$path');
      final request = await client.openUrl(method, uri);
      request.headers.set('content-type', 'application/json');
      request.headers.set(
        'authorization',
        'Bearer manager-token-0123456789abcdef',
      );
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

  test('GET /v1/mcp/config mengembalikan snapshot', () async {
    final r = await send('GET', '/v1/mcp/config');
    expect(r['status'], 200);
    expect(r['body']['max_servers'], 8);
    expect((r['body']['servers'] as List).length, 1);
  });

  test('POST /v1/mcp/config meng-upsert server', () async {
    final r = await send('POST', '/v1/mcp/config', body: {
      'id': 'remote',
      'type': 'http',
      'url': 'https://mcp.example.com',
      'allow': ['search'],
    });
    expect(r['status'], 200);
    expect(r['body']['ok'], isTrue);
    expect(lastUpsert?['id'], 'remote');
  });

  test('POST tanpa id -> 400; id invalid -> 400 dari manager', () async {
    final missing = await send('POST', '/v1/mcp/config', body: {'type': 'http'});
    expect(missing['status'], 400);
    expect(missing['body']['ok'], isFalse);

    final bad = await send('POST', '/v1/mcp/config',
        body: {'id': 'BAD ID', 'type': 'stdio', 'command': 'x', 'allow': ['t']});
    expect(bad['status'], 400);
    expect(lastUpsert, isNull);
  });

  test('DELETE /v1/mcp/config/<id> menghapus server', () async {
    final r = await send('DELETE', '/v1/mcp/config/local-tools');
    expect(r['status'], 200);
    expect(r['body']['ok'], isTrue);
    expect(lastDeletedId, 'local-tools');
  });

  test('PATCH /v1/mcp/config/<id>/enabled toggle enabled', () async {
    final r = await send(
      'PATCH',
      '/v1/mcp/config/local-tools/enabled',
      body: {'enabled': false},
    );
    expect(r['status'], 200);
    expect(r['body']['ok'], isTrue);
    expect(lastToggledId, 'local-tools');
    expect(lastToggledEnabled, isFalse);

    final invalid = await send(
      'PATCH',
      '/v1/mcp/config/local-tools/enabled',
      body: {'enabled': 'yes'},
    );
    expect(invalid['status'], 400);
  });

  test('POST /v1/tools/enabled toggle tool registry', () async {
    final r = await send('POST', '/v1/tools/enabled',
        body: {'tool': 'shell', 'enabled': false});
    expect(r['status'], 200);
    expect(r['body']['ok'], isTrue);
    expect(lastToggledTool, 'shell');
    expect(lastToolEnabled, isFalse);

    final invalid = await send('POST', '/v1/tools/enabled',
        body: {'enabled': false});
    expect(invalid['status'], 400);
  });

  test('callback null -> 501 not_implemented', () async {
    final bare = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
    );
    await bare.start();
    final client = HttpClient();
    try {
      Future<Map<String, dynamic>> hit(String method, String path,
          {Object? body}) async {
        final uri =
            Uri.parse('http://127.0.0.1:${bare.boundPort}$path');
        final req = await client.openUrl(method, uri);
        req.headers.set('content-type', 'application/json');
        req.headers.set('authorization', 'Bearer manager-token-0123456789abcdef');
        if (body != null) req.add(utf8.encode(jsonEncode(body)));
        final res = await req.close();
        final text = await res.transform(utf8.decoder).join();
        return {
          'status': res.statusCode,
          'body': text.isEmpty
              ? <String, dynamic>{}
              : jsonDecode(text) as Map<String, dynamic>,
        };
      }

      expect((await hit('GET', '/v1/mcp/config'))['status'], 501);
      expect(
          (await hit('POST', '/v1/mcp/config', body: {'id': 'x'}))['status'],
          501);
      expect((await hit('DELETE', '/v1/mcp/config/x'))['status'], 501);
      expect(
        (await hit('PATCH', '/v1/mcp/config/x/enabled',
            body: {'enabled': true}))['status'],
        501,
      );
      expect(
        (await hit('POST', '/v1/tools/enabled',
            body: {'tool': 'shell', 'enabled': true}))['status'],
        501,
      );
    } finally {
      client.close(force: true);
      await bare.stop();
    }
  });
}
