import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// Paritas runtime GUI-P4: ESTOP (`GET/POST /v1/estop`), insight pemakaian
/// (`GET /v1/insights?days=N`), dan kompaksi manual sesi
/// (`POST /v1/sessions/<id>/compact`). Callback null -> 501 fail-closed.
void main() {
  late HttpApiServer server;
  late bool withHandlers;
  late bool? engagedArg;
  late String? engagedReason;
  late int? insightsDays;

  HttpApiServer build() => HttpApiServer(
        onMessage: (_) async => 'ok',
        authToken: 'manager-token-0123456789abcdef',
        port: 0,
        estopProvider: withHandlers
            ? () async => {
                  'engaged': engagedArg == true,
                  if (engagedReason != null) 'reason': engagedReason,
                }
            : null,
        estopSetter: withHandlers
            ? (engaged, reason) async {
                engagedArg = engaged;
                engagedReason = reason;
                return {
                  'ok': true,
                  'engaged': engaged,
                  if (reason != null) 'reason': reason,
                };
              }
            : null,
        insightsProvider: withHandlers
            ? (days) async {
                insightsDays = days;
                return {
                  'days': days,
                  'empty': days > 365,
                  'overview': {'turns': 3},
                  'otel': {'enabled': false},
                };
              }
            : null,
        listingDraftProvider: withHandlers
            ? (body) async {
                final name = '${body['name'] ?? ''}'.trim();
                if (name.isEmpty) {
                  throw ArgumentError('name wajib ada');
                }
                return {
                  'ok': true,
                  'id': 'draft-test-1',
                  'name': name,
                  'total_platforms': 2,
                  'packages': [
                    {'platform': 'x', 'body': 'tes'},
                  ],
                };
              }
            : null,
        lessonsProvider: withHandlers
            ? () async => [
                  {
                    'id': 'l1',
                    'trigger': 'deploy gagal',
                    'insight': 'cek versi SDK',
                    'action': 'analyze dulu',
                    'times_reinforced': 2,
                    'is_successful': true,
                  },
                ]
            : null,
        lessonDistillProvider: withHandlers
            ? (body) async {
                final min = body['min_reinforce'];
                if (min != null && min is! int) {
                  throw ArgumentError('min_reinforce harus integer');
                }
                return {
                  'ok': true,
                  'distilled': ['lesson-l1'],
                  'skipped': <String>[],
                  'findings': <String>[],
                  'considered': 1,
                };
              }
            : null,
        assetUploadProvider: withHandlers
            ? (bytes, mime, filename) async {
                // docs/80 — mini-store ala AssetStore: mime allowlist + id
                // sha256-hex (di test: 'a' * 64) + URL publik.
                if (mime != 'image/png') {
                  throw ArgumentError('tipe aset tidak didukung: $mime');
                }
                if (bytes.isEmpty) {
                  throw ArgumentError('aset kosong');
                }
                const id = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
                    'aaaaaaaaaaaaaaaaaaaaaaaa';
                return {
                  'id': id,
                  'url': 'https://tiko.example.com/v1/assets/$id',
                  'mime': mime,
                  'bytes': bytes.length,
                  'sha256': id,
                  if (filename != null) 'filename': filename,
                };
              }
            : null,
        assetGetProvider: withHandlers
            ? (id) async {
                const idB = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'
                    'bbbbbbbbbbbbbbbbbbbbbbbb';
                if (id == idB) {
                  return {'id': id, 'mime': 'image/png', 'bytes': [1, 2, 3]};
                }
                return null;
              }
            : null,
        sessionCompactor: withHandlers
            ? (id) async {
                if (id == 'missing') {
                  throw StateError('session tidak ditemukan: $id');
                }
                return {'ok': true, 'message': 'ringkas $id'};
              }
            : null,
      );

  setUp(() async {
    withHandlers = true;
    engagedArg = null;
    engagedReason = null;
    insightsDays = null;
    server = build();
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

  test('estop GET: status snapshot', () async {
    engagedArg = true;
    engagedReason = 'maintenansi';
    final res = await send('GET', '/v1/estop');
    expect(res['status'], 200);
    expect(res['body']['engaged'], true);
    expect(res['body']['reason'], 'maintenansi');
  });

  test('estop POST engage: butuh reason -> 400', () async {
    final res = await send('POST', '/v1/estop', body: {'engaged': true});
    expect(res['status'], 400);
    expect(res['body']['code'], 'invalid_request');
  });

  test('estop POST engage: ok + reason diteruskan', () async {
    final res = await send('POST', '/v1/estop',
        body: {'engaged': true, 'reason': 'deploy'});
    expect(res['status'], 200);
    expect(res['body']['engaged'], true);
    expect(engagedArg, true);
    expect(engagedReason, 'deploy');
  });

  test('estop POST release: tanpa reason boleh', () async {
    final res = await send('POST', '/v1/estop', body: {'engaged': false});
    expect(res['status'], 200);
    expect(engagedArg, false);
  });

  test('estop POST: engaged bukan boolean -> 400', () async {
    final res = await send('POST', '/v1/estop', body: {'engaged': 'yes'});
    expect(res['status'], 400);
    expect(res['body']['code'], 'invalid_request');
  });

  test('estop: callback null -> 501', () async {
    withHandlers = false;
    await server.stop();
    server = build();
    await server.start();
    final res = await send('GET', '/v1/estop');
    expect(res['status'], 501);
    expect(res['body']['code'], 'not_implemented');
  });

  test('insights GET: days default 30', () async {
    final res = await send('GET', '/v1/insights');
    expect(res['status'], 200);
    expect(insightsDays, 30);
    expect(res['body']['overview']['turns'], 3);
    expect(res['body']['otel']['enabled'], isFalse);
  });

  test('insights GET: days dari query + clamp 1..365', () async {
    await send('GET', '/v1/insights?days=7');
    expect(insightsDays, 7);
    await send('GET', '/v1/insights?days=10000');
    expect(insightsDays, 365);
    await send('GET', '/v1/insights?days=abc');
    expect(insightsDays, 30);
  });

  test('insights: callback null -> 501', () async {
    withHandlers = false;
    await server.stop();
    server = build();
    await server.start();
    final res = await send('GET', '/v1/insights');
    expect(res['status'], 501);
  });

  test('listing draft POST: body diteruskan ke provider (docs/76)', () async {
    final res = await send(
      'POST',
      '/v1/listing/draft',
      body: {'name': 'Kerajinan Bambu', 'price': 150000},
    );
    expect(res['status'], 200);
    expect(res['body']['ok'], isTrue);
    expect(res['body']['name'], 'Kerajinan Bambu');
    expect(res['body']['total_platforms'], 2);
  });

  test('listing draft POST: name kosong -> 400 invalid_request', () async {
    final res = await send('POST', '/v1/listing/draft', body: {'name': '  '});
    expect(res['status'], 400);
    expect(res['body']['error'], contains('name wajib ada'));
  });

  test('listing draft: callback null -> 501 (fail-closed, docs/76)',
      () async {
    withHandlers = false;
    await server.stop();
    server = build();
    await server.start();
    final res = await send(
      'POST',
      '/v1/listing/draft',
      body: {'name': 'x', 'price': 1},
    );
    expect(res['status'], 501);
    expect(res['body']['error'], contains('listing draft not configured'));
  });

  test('lessons GET: daftar lesson refleksi (docs/77)', () async {
    final res = await send('GET', '/v1/lessons');
    expect(res['status'], 200);
    expect((res['body']['lessons'] as List).single['id'], 'l1');
  });

  test('lessons GET: callback null -> 501 (fail-closed, docs/77)', () async {
    withHandlers = false;
    await server.stop();
    server = build();
    await server.start();
    final res = await send('GET', '/v1/lessons');
    expect(res['status'], 501);
    expect(res['body']['error'], contains('lessons not configured'));
  });

  test('lessons distill POST: hasil distilasi (docs/77)', () async {
    final res = await send(
      'POST',
      '/v1/lessons/distill',
      body: {'min_reinforce': 2},
    );
    expect(res['status'], 200);
    expect(res['body']['ok'], isTrue);
    expect(res['body']['distilled'], ['lesson-l1']);
  });

  test('lessons distill POST: min_reinforce non-int -> 400', () async {
    final res = await send(
      'POST',
      '/v1/lessons/distill',
      body: {'min_reinforce': 'banyak'},
    );
    expect(res['status'], 400);
    expect(res['body']['code'], 'invalid_request');
  });

  test('lessons distill: callback null -> 501 (fail-closed, docs/77)',
      () async {
    withHandlers = false;
    await server.stop();
    server = build();
    await server.start();
    final res = await send('POST', '/v1/lessons/distill', body: {});
    expect(res['status'], 501);
    expect(res['body']['error'], contains('lesson distill not configured'));
  });

  test('compact sesi: ok', () async {
    final res = await send('POST', '/v1/sessions/flutter%3Adefault/compact');
    expect(res['status'], 200);
    expect(res['body']['ok'], true);
    expect(res['body']['message'], 'ringkas flutter:default');
  });

  test('compact sesi: id invalid -> 400', () async {
    final res = await send('POST', '/v1/sessions/a%2Fb/compact');
    expect(res['status'], 400);
    expect(res['body']['code'], 'invalid_request');
  });

  test('compact sesi: sesi tidak ada -> 404', () async {
    final res = await send('POST', '/v1/sessions/missing/compact');
    expect(res['status'], 404);
    expect(res['body']['code'], 'not_found');
  });

  test('compact sesi: callback null -> 501', () async {
    withHandlers = false;
    await server.stop();
    server = build();
    await server.start();
    final res = await send('POST', '/v1/sessions/x/compact');
    expect(res['status'], 501);
  });

  // docs/80 — asset host internal (upload base64 + serving publik).
  const assetIdA =
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  const assetIdB =
      'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

  test('assets POST: upload png → id + URL publik (docs/80)', () async {
    final res = await send(
      'POST',
      '/v1/assets',
      body: {
        'mime': 'image/png',
        'data_base64': base64Encode([1, 2, 3]),
        'filename': 'snap.png',
      },
    );
    expect(res['status'], 200);
    expect(res['body']['id'], assetIdA);
    expect(res['body']['url'], 'https://tiko.example.com/v1/assets/$assetIdA');
    expect(res['body']['filename'], 'snap.png');
  });

  test('assets POST: mime di luar allowlist → 400', () async {
    final res = await send(
      'POST',
      '/v1/assets',
      body: {'mime': 'application/zip', 'data_base64': base64Encode([1])},
    );
    expect(res['status'], 400);
    expect(res['body']['code'], 'invalid_request');
  });

  test('assets POST: data_base64 tidak valid → 400', () async {
    final res = await send(
      'POST',
      '/v1/assets',
      body: {'mime': 'image/png', 'data_base64': 'bukan-base64!!!'},
    );
    expect(res['status'], 400);
  });

  test('assets POST: data_base64 kosong → 400', () async {
    final res = await send(
      'POST',
      '/v1/assets',
      body: {'mime': 'image/png'},
    );
    expect(res['status'], 400);
  });

  test('assets POST: callback null → 501 (fail-closed)', () async {
    withHandlers = false;
    await server.stop();
    server = build();
    await server.start();
    final res = await send(
      'POST',
      '/v1/assets',
      body: {'mime': 'image/png', 'data_base64': base64Encode([1])},
    );
    expect(res['status'], 501);
    expect(res['body']['error'], contains('asset host not configured'));
  });

  Future<(int, HttpClientResponse)> getRaw(String path,
      {bool auth = true}) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('http://127.0.0.1:${server.boundPort}$path');
      final request = await client.openUrl('GET', uri);
      if (auth) {
        request.headers.set(
          'authorization',
          'Bearer manager-token-0123456789abcdef',
        );
      }
      final response = await request.close();
      await response.drain<void>();
      return (response.statusCode, response);
    } finally {
      client.close();
    }
  }

  test('assets GET publik: byte tersaji tanpa auth + immutable (docs/80)',
      () async {
    final (status, res) = await getRaw('/v1/assets/$assetIdB', auth: false);
    expect(status, 200);
    expect(res.headers.contentType?.mimeType, 'image/png');
    expect(res.headers.value('cache-control'), contains('immutable'));
    expect(res.headers.value('x-content-type-options'), 'nosniff');
  });

  test('assets GET: id tidak dikenal → 404', () async {
    final (status, _) = await getRaw('/v1/assets/${'c' * 64}', auth: false);
    expect(status, 404);
  });

  test('assets GET: id di luar pola hex → tetap butuh auth (fail-closed)',
      () async {
    final (status, _) = await getRaw('/v1/assets/bukan-hex', auth: false);
    expect(status, 401);
  });

  test('assets GET: callback null → 501', () async {
    withHandlers = false;
    await server.stop();
    server = build();
    await server.start();
    final (status, _) = await getRaw('/v1/assets/$assetIdB');
    expect(status, 501);
  });
}
