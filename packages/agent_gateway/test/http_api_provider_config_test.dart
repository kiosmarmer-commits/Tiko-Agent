import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// Provider config wizard (GUI-P0): GET/POST/DELETE `/v1/providers/config`,
/// POST `/v1/providers/test`, dan GET `/v1/providers/presets` di atas
/// callbacks wiring — 501 bila callback null, 400 body invalid.
void main() {
  late HttpApiServer server;
  late Map<String, dynamic>? lastUpsert;
  late String? lastDeletedId;
  late Map<String, dynamic>? lastTestBody;

  setUp(() async {
    lastUpsert = null;
    lastDeletedId = null;
    lastTestBody = null;
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      providerConfigProvider: () async => {
        'default': 'mock',
        'providers': [
          {'id': 'mock', 'type': 'mock', 'enabled': true},
        ],
        'presets': <Map<String, dynamic>>[],
      },
      providerConfigWriter: (body) async {
        lastUpsert = body;
        return {'ok': true, 'id': body['id'], 'revision': 7};
      },
      providerConfigDeleter: (id) async {
        lastDeletedId = id;
        return {'ok': true, 'id': id};
      },
      providerTestHandler: (body) async {
        lastTestBody = body;
        return {'ok': true, 'status': 200, 'models': 3};
      },
      providerPresetsProvider: () async => {
        'presets': [
          {'id': 'openai', 'base_url': 'https://api.openai.com/v1'},
        ],
      },
      providerReloadHandler: () async => {
        'ok': true,
        'providers': ['mock'],
        'default': 'mock',
        'restart_required': false,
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

  test('GET /v1/providers/config mengembalikan snapshot', () async {
    final r = await send('GET', '/v1/providers/config');
    expect(r['status'], 200);
    expect(r['body']['default'], 'mock');
    expect((r['body']['providers'] as List).length, 1);
  });

  test('POST /v1/providers/config meneruskan body', () async {
    final r = await send('POST', '/v1/providers/config', body: {
      'id': 'openai-main',
      'type': 'openai',
      'api_key': 'sk-x',
    });
    expect(r['status'], 200);
    expect(r['body']['ok'], isTrue);
    expect(r['body']['revision'], 7);
    expect(lastUpsert?['id'], 'openai-main');
  });

  test('POST tanpa id → 400 invalid_request', () async {
    final r = await send('POST', '/v1/providers/config', body: {'type': 'x'});
    expect(r['status'], 400);
    expect(r['body']['code'], 'invalid_request');
  });

  test('DELETE /v1/providers/config/<id> meneruskan id', () async {
    final r = await send('DELETE', '/v1/providers/config/old-provider');
    expect(r['status'], 200);
    expect(r['body']['id'], 'old-provider');
    expect(lastDeletedId, 'old-provider');
  });

  test('POST /v1/providers/test meneruskan body probe', () async {
    final r = await send('POST', '/v1/providers/test', body: {
      'type': 'openai_compat',
      'base_url': 'http://127.0.0.1:9/v1',
      'api_key': 'sk-x',
    });
    expect(r['status'], 200);
    expect(r['body']['ok'], isTrue);
    expect(lastTestBody?['type'], 'openai_compat');
  });

  test('GET /v1/providers/presets mengembalikan katalog', () async {
    final r = await send('GET', '/v1/providers/presets');
    expect(r['status'], 200);
    expect((r['body']['presets'] as List).first['id'], 'openai');
  });

  test('POST /v1/providers/config/reload → hot-reload ok', () async {
    final r = await send('POST', '/v1/providers/config/reload');
    expect(r['status'], 200);
    expect(r['body']['ok'], isTrue);
    expect(r['body']['restart_required'], isFalse);
  });

  test('POST /v1/providers/config/reload: config invalid → 400', () async {
    await server.stop();
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      providerReloadHandler: () async =>
          throw StateError('config tidak valid \u2014 reload dibatalkan'),
    );
    await server.start();
    final r = await send('POST', '/v1/providers/config/reload');
    expect(r['status'], 400);
    expect(r['body']['code'], 'invalid_request');
  });

  test('callback null → 501 not_implemented', () async {
    final bare = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
    );
    await bare.start();
    final client = HttpClient();
    try {
      for (final spec in [
        ('GET', '/v1/providers/config', null),
        ('POST', '/v1/providers/config', <String, dynamic>{}),
        ('DELETE', '/v1/providers/config/x', null),
        ('POST', '/v1/providers/test', <String, dynamic>{}),
        ('GET', '/v1/providers/presets', null),
      ]) {
        final uri =
            Uri.parse('http://127.0.0.1:${bare.boundPort}${spec.$2}');
        final request = await client.openUrl(spec.$1, uri);
        request.headers.set('authorization',
            'Bearer manager-token-0123456789abcdef');
        final body = spec.$3;
        if (body != null) {
          request.headers.set('content-type', 'application/json');
          request.add(utf8.encode(jsonEncode(body)));
        }
        final response = await request.close();
        expect(response.statusCode, 501, reason: '${spec.$1} ${spec.$2}');
        await response.drain<void>();
      }
    } finally {
      client.close(force: true);
      await bare.stop();
    }
  });
}
