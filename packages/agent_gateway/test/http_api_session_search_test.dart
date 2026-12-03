import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// GET /v1/sessions/search — pencarian isi pesan lintas sesi (GUI History):
/// q wajib (400), tanpa handler → 501, handler terpasang → daftar hit JSON.
void main() {
  late HttpApiServer server;
  late String? searchedQuery;
  late int searchedLimit;

  setUp(() async {
    searchedQuery = null;
    searchedLimit = 0;
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      sessionSearch: (query, {required int limit}) async {
        searchedQuery = query;
        searchedLimit = limit;
        if (query == 'kosong') return <Map<String, dynamic>>[];
        return [
          {
            'session_id': 's1',
            'role': 'user',
            'snippet': '…analisa data penjualan…',
            'score': 2.5,
            'title': 'Riset Q1',
            'timestamp': '2026-12-01T08:00:00.000Z',
          },
        ];
      },
    );
    await server.start();
  });

  tearDown(() async {
    await server.stop();
  });

  Future<(int, Map<String, dynamic>, String)> send(String path) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('http://127.0.0.1:${server.boundPort}$path');
      final request = await client.openUrl('GET', uri);
      request.headers
          .set('authorization', 'Bearer manager-token-0123456789abcdef');
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      final decoded = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>;
      return (response.statusCode, decoded, text);
    } finally {
      client.close(force: true);
    }
  }

  test('meneruskan q/limit ke handler dan mengembalikan hit', () async {
    final (status, body, _) =
        await send('/v1/sessions/search?q=penjualan&limit=5');
    expect(status, 200);
    expect(searchedQuery, 'penjualan');
    expect(searchedLimit, 5);
    expect(body['query'], 'penjualan');
    final hits = body['hits'] as List<dynamic>;
    expect(hits, hasLength(1));
    expect((hits.first as Map<String, dynamic>)['session_id'], 's1');
  });

  test('tanpa q mengembalikan 400', () async {
    final (status, body, _) = await send('/v1/sessions/search');
    expect(status, 400);
    expect(body['code'], 'invalid_request');
  });

  test('tanpa handler mengembalikan 501', () async {
    final bare = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
    );
    await bare.start();
    final client = HttpClient();
    try {
      final uri = Uri.parse(
        'http://127.0.0.1:${bare.boundPort}/v1/sessions/search?q=x',
      );
      final request = await client.openUrl('GET', uri);
      request.headers
          .set('authorization', 'Bearer manager-token-0123456789abcdef');
      final response = await request.close();
      expect(response.statusCode, 501);
    } finally {
      client.close(force: true);
      await bare.stop();
    }
  });

  test('hasil kosong tetap 200 dengan hits []', () async {
    final (status, body, _) = await send('/v1/sessions/search?q=kosong');
    expect(status, 200);
    expect(body['hits'], isEmpty);
  });
}
