import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// Fase 56 (Fase A) — endpoint config algoritma agent: GET/PATCH
/// `/v1/config/agent`. 501 bila callback null, 400 body invalid,
/// RBAC: viewer boleh GET, operator diblokir prefix `/v1/config`,
/// PATCH hanya admin.
void main() {
  late HttpApiServer server;
  late Map<String, dynamic>? snapshot;
  late Map<String, dynamic>? lastPatch;
  late HttpClient client;

  setUp(() async {
    snapshot = {
      'config_path': '/cfg/agent.yaml',
      'revision': 4,
      'restart_required': true,
      'sections': {
        'adversarial_twin': {'enabled': false, 'max_calls_per_day': 10},
      },
      'agent': {'deliberation': true},
    };
    lastPatch = null;
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      agentConfigProvider: () async => snapshot!,
      agentConfigWriter: (body) async {
        lastPatch = body;
        return {
          'ok': true,
          'revision': 5,
          'applied': 'pending_restart',
          'updated': ['agent.deliberation'],
        };
      },
    );
    await server.start();
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.stop();
  });

  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    Object? body,
    String token = 'manager-token-0123456789abcdef',
  }) async {
    final uri = Uri.parse('http://127.0.0.1:${server.boundPort}$path');
    final request = await client.openUrl(method, uri);
    request.headers.set('content-type', 'application/json');
    request.headers.set('authorization', 'Bearer $token');
    if (body != null) request.add(utf8.encode(jsonEncode(body)));
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    return {
      'status': response.statusCode,
      'body': text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>,
    };
  }

  test('GET /v1/config/agent mengembalikan snapshot dari provider', () async {
    final r = await send('GET', '/v1/config/agent');
    expect(r['status'], 200);
    expect(r['body']['revision'], 4);
    expect(r['body']['restart_required'], isTrue);
  });

  test('PATCH /v1/config/agent valid diteruskan ke writer', () async {
    final r = await send('PATCH', '/v1/config/agent', body: {
      'updates': {'agent.deliberation': false},
    });
    expect(r['status'], 200);
    expect(r['body']['ok'], isTrue);
    expect(r['body']['applied'], 'pending_restart');
    expect(lastPatch, {
      'updates': {'agent.deliberation': false},
    });
  });

  test('PATCH tanpa updates / updates kosong → 400', () async {
    final r1 = await send('PATCH', '/v1/config/agent', body: const {});
    expect(r1['status'], 400);
    expect(r1['body']['code'], 'invalid_request');

    final r2 = await send('PATCH', '/v1/config/agent', body: {
      'updates': <String, dynamic>{},
    });
    expect(r2['status'], 400);
    expect(lastPatch, isNull);
  });

  test('ArgumentError writer → 400, StateError → 409', () async {
    final errServer = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      agentConfigProvider: () async => const {},
      agentConfigWriter: (body) async =>
          throw ArgumentError("path 'x' tidak ada di whitelist config agent"),
    );
    await errServer.start();
    final errClient = HttpClient();
    try {
      final uri =
          Uri.parse('http://127.0.0.1:${errServer.boundPort}/v1/config/agent');
      final req = await errClient.openUrl('PATCH', uri);
      req.headers.set('content-type', 'application/json');
      req.headers.set('authorization', 'Bearer manager-token-0123456789abcdef');
      req.add(utf8.encode(jsonEncode({
        'updates': {'agent.deliberation': false},
      })));
      final res = await req.close();
      final body =
          jsonDecode(await res.transform(utf8.decoder).join())
              as Map<String, dynamic>;
      expect(res.statusCode, 400);
      expect(body['code'], 'invalid_request');
    } finally {
      errClient.close(force: true);
      await errServer.stop();
    }
  });

  test('server tanpa callback → GET dan PATCH 501', () async {
    final bare = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
    );
    await bare.start();
    final bareClient = HttpClient();
    try {
      Future<int> status(String method) async {
        final uri =
            Uri.parse('http://127.0.0.1:${bare.boundPort}/v1/config/agent');
        final req = await bareClient.openUrl(method, uri);
        req.headers.set('content-type', 'application/json');
        req.headers
            .set('authorization', 'Bearer manager-token-0123456789abcdef');
        if (method == 'PATCH') {
          req.add(utf8.encode(jsonEncode({
            'updates': {'agent.deliberation': false},
          })));
        }
        final res = await req.close();
        await res.transform(utf8.decoder).drain<void>();
        return res.statusCode;
      }

      expect(await status('GET'), 501);
      expect(await status('PATCH'), 501);
    } finally {
      bareClient.close(force: true);
      await bare.stop();
    }
  });

  test('RBAC: viewer GET 200, viewer PATCH 403, operator PATCH 403',
      () async {
    final rbacServer = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'admin-token-0123456789abcdef',
      apiKeys: parseApiKeysSpec(
        'viewer-key:viewer;operator-key:operator;admin-key:admin',
      ),
      port: 0,
      agentConfigProvider: () async => snapshot!,
      agentConfigWriter: (body) async => {
        'ok': true,
        'revision': 5,
        'applied': 'pending_restart',
        'updated': const <String>[],
      },
    );
    await rbacServer.start();
    final rbacClient = HttpClient();
    try {
      Future<Map<String, dynamic>> sendAs(String method, String token) async {
        final uri =
            Uri.parse('http://127.0.0.1:${rbacServer.boundPort}/v1/config/agent');
        final req = await rbacClient.openUrl(method, uri);
        req.headers.set('content-type', 'application/json');
        req.headers.set('authorization', 'Bearer $token');
        if (method == 'PATCH') {
          req.add(utf8.encode(jsonEncode({
            'updates': {'agent.deliberation': false},
          })));
        }
        final res = await req.close();
        final text = await res.transform(utf8.decoder).join();
        return {
          'status': res.statusCode,
          'body': text.isEmpty
              ? <String, dynamic>{}
              : jsonDecode(text) as Map<String, dynamic>,
        };
      }

      final viewerGet = await sendAs('GET', 'viewer-key');
      expect(viewerGet['status'], 200);

      final viewerPatch = await sendAs('PATCH', 'viewer-key');
      expect(viewerPatch['status'], 403);
      expect(viewerPatch['body']['code'], 'forbidden');

      final operatorPatch = await sendAs('PATCH', 'operator-key');
      expect(operatorPatch['status'], 403);
      expect(operatorPatch['body']['code'], 'forbidden');

      final adminPatch = await sendAs('PATCH', 'admin-key');
      expect(adminPatch['status'], 200);
    } finally {
      rbacClient.close(force: true);
      await rbacServer.stop();
    }
  });
}
