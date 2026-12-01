import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

void main() {
  test('GET /v1/swarm/snapshot mengembalikan snapshot atau 404/501', () async {
    Future<Map<String, dynamic>> send(HttpApiServer server, String path) async {
      final client = HttpClient();
      try {
        final request = await client.getUrl(
          Uri.parse('http://127.0.0.1:${server.boundPort}$path'),
        );
        request.headers.set(
          'authorization',
          'Bearer manager-token-0123456789abcdef',
        );
        final response = await request.close();
        final text = await response.transform(utf8.decoder).join();
        return {
          'status': response.statusCode,
          'body': text.isEmpty ? <String, dynamic>{} : jsonDecode(text),
        };
      } finally {
        client.close(force: true);
      }
    }

    final configured = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      swarmSnapshotProvider: () async => {
        'updated_at': '2026-01-01T00:00:00Z',
        'runs': [
          {'run_id': 'r1', 'status': 'running'},
        ],
      },
    );
    await configured.start();
    try {
      final r = await send(configured, '/v1/swarm/snapshot');
      expect(r['status'], 200);
      expect(r['body']['runs'], hasLength(1));
      expect(r['body']['runs'][0]['run_id'], 'r1');
    } finally {
      await configured.stop();
    }

    final empty = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      swarmSnapshotProvider: () async => null,
    );
    await empty.start();
    try {
      final r = await send(empty, '/v1/swarm/snapshot');
      expect(r['status'], 404);
      expect(r['body']['code'], 'not_found');
    } finally {
      await empty.stop();
    }

    final bare = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
    );
    await bare.start();
    try {
      final r = await send(bare, '/v1/swarm/snapshot');
      expect(r['status'], 501);
      expect(r['body']['code'], 'not_implemented');
    } finally {
      await bare.stop();
    }
  });
}
