import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// GUI provider error UX: katalog model SEMUA provider
/// (`GET /v1/providers/models`) dan aksi pull model
/// (`POST /v1/providers/<id>/models/pull`) di atas callbacks wiring.
void main() {
  late HttpApiServer server;
  String? pulledProvider;
  String? pulledModel;
  String? pullMode;

  setUp(() async {
    pulledProvider = null;
    pulledModel = null;
    pullMode = null;
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'catalog-token-0123456789abcdef',
      port: 0,
      allProviderModelsProvider: () async => {
        'providers': {
          'ollama_local': {
            'models': <String>['qwen3.5:0.8b'],
            'configured_model': 'qwen2.5:3b',
            'can_pull': true,
          },
          'mock': {'models': <String>[], 'can_pull': false},
        },
      },
      providerModels: (providerId) async => {
        'provider': providerId,
        'models': <String>['m1'],
        'count': 1,
        'discovered': true,
      },
      providerModelPullHandler: (providerId, model) async {
        pulledProvider = providerId;
        pulledModel = model;
        switch (pullMode) {
          case 'argument':
            throw ArgumentError('nama model tidak valid');
          case 'state':
            throw StateError('provider tidak dikenal: $providerId');
          default:
            return {'ok': true, 'provider': providerId, 'model': model};
        }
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
          'Bearer catalog-token-0123456789abcdef',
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

  test('GET /v1/providers/models mengembalikan katalog semua provider', () async {
    final r = await send('GET', '/v1/providers/models');
    expect(r['status'], 200);
    final providers = r['body']['providers'] as Map;
    expect(providers['ollama_local']['models'], ['qwen3.5:0.8b']);
    expect(providers['ollama_local']['configured_model'], 'qwen2.5:3b');
    expect(providers['ollama_local']['can_pull'], isTrue);
    expect(providers['mock']['can_pull'], isFalse);
  });

  test('GET /v1/providers/models tanpa auth 401', () async {
    final r = await send('GET', '/v1/providers/models', auth: false);
    expect(r['status'], 401);
  });

  test('GET /v1/providers/<id>/models per-provider tetap bekerja', () async {
    final r = await send('GET', '/v1/providers/ollama_local/models');
    expect(r['status'], 200);
    expect(r['body']['models'], ['m1']);
  });

  test('POST pull tanpa model 400', () async {
    final r = await send(
      'POST',
      '/v1/providers/ollama_local/models/pull',
      body: {},
    );
    expect(r['status'], 400);
    expect(pulledProvider, isNull);
  });

  test('POST pull valid memanggil handler dengan arg yang benar', () async {
    final r = await send(
      'POST',
      '/v1/providers/ollama_local/models/pull',
      body: {'model': 'qwen2.5:3b'},
    );
    expect(r['status'], 200);
    expect(r['body']['ok'], isTrue);
    expect(pulledProvider, 'ollama_local');
    expect(pulledModel, 'qwen2.5:3b');
  });

  test('POST pull ArgumentError handler dipetakan 400', () async {
    pullMode = 'argument';
    final r = await send(
      'POST',
      '/v1/providers/ollama_local/models/pull',
      body: {'model': 'x'},
    );
    expect(r['status'], 400);
  });

  test('POST pull StateError handler dipetakan 409', () async {
    pullMode = 'state';
    final r = await send(
      'POST',
      '/v1/providers/ollama_local/models/pull',
      body: {'model': 'x'},
    );
    expect(r['status'], 409);
  });

  test('POST pull path provider kosong 404', () async {
    final r = await send(
      'POST',
      '/v1/providers//models/pull',
      body: {'model': 'x'},
    );
    expect(r['status'], 404);
  });
}
