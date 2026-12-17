import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// Health server MCP (docs/115, read-only): `GET /v1/mcp/health` — status
/// loader per server dari runtime; 501 not_implemented bila callback null.
void main() {
  late HttpApiServer server;

  setUp(() async {
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      mcpHealthProvider: () async => {
        'started': true,
        'configured': <Map<String, dynamic>>[],
        'loader': [
          {'id': 'local-tools', 'status': 'ready', 'tools': 3},
          {
            'id': 'broken',
            'status': 'failed',
            'detail': 'connection refused',
          },
        ],
      },
    );
    await server.start();
  });

  tearDown(() async {
    await server.stop();
  });

  Future<Map<String, dynamic>> send(String method, String path) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('http://127.0.0.1:${server.boundPort}$path');
      final request = await client.openUrl(method, uri);
      request.headers.set('authorization', 'Bearer manager-token-0123456789abcdef');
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

  test('GET /v1/mcp/health mengembalikan status loader per server', () async {
    final r = await send('GET', '/v1/mcp/health');
    expect(r['status'], 200);
    expect(r['body']['started'], isTrue);
    final loader = r['body']['loader'] as List;
    expect(loader, hasLength(2));
    expect((loader.first as Map)['status'], 'ready');
    expect((loader.last as Map)['status'], 'failed');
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
      final uri = Uri.parse('http://127.0.0.1:${bare.boundPort}/v1/mcp/health');
      final req = await client.openUrl('GET', uri);
      req.headers.set('authorization', 'Bearer manager-token-0123456789abcdef');
      final res = await req.close();
      expect(res.statusCode, 501);
    } finally {
      client.close(force: true);
      await bare.stop();
    }
  });
}
