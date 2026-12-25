import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:tiko_sdk/tiko_sdk.dart';
import 'package:test/test.dart';

/// Fake agentd minimal di loopback untuk pengujian deterministik:
/// satu handler saja, dengan flag skenario yang bisa diubah per tes.
void main() {
  late HttpServer server;
  late TikoClient client;
  final received = <RequestRecord>[];
  var failMessagesWith500 = false;
  var flakyHits = 0;

  Future<void> handle(HttpRequest req) async {
    final path = req.uri.path;

    // Route WS sebelum membaca body — sama seperti agentd asli, karena
    // upgrade WebSocket butuh stream request yang belum dikonsumsi.
    if (path == '/v1/stream' &&
        req.uri.queryParameters['ticket'] == 'tiket-123') {
      print('WS-SERVER: permintaan upgrade diterima');
      final ws = await WebSocketTransformer.upgrade(req);
      print('WS-SERVER: upgrade selesai');
      // Listener tetap terpasang seperti agentd asli (ws.listen) — tanpa
      // ini, close handshake dari klien tidak pernah selesai.
      final gotPing = Completer<void>();
      ws.listen(
        (_) {
          if (!gotPing.isCompleted) gotPing.complete();
        },
        onDone: () {
          if (!gotPing.isCompleted) gotPing.complete();
        },
        cancelOnError: false,
      );
      // Pola terbukti (http_api_ws_progress_test): klien mengirim duluan,
      // server merespons — hindari race frame-before-handshake.
      try {
        await gotPing.future.timeout(const Duration(seconds: 5));
      } catch (_) {
        // best-effort: frame klien tidak datang, tetap balas hello.
      }
      print('WS-SERVER: kirim hello');
      ws.add(jsonEncode({'type': 'hello', 'session': 's1'}));
      return;
    }

    final body = await utf8.decoder.bind(req).join();
    received.add(
      RequestRecord(
        method: req.method,
        path: path,
        authorization: req.headers.value(HttpHeaders.authorizationHeader),
        idempotencyKey: req.headers.value('idempotency-key'),
        body: body,
      ),
    );
    if (path == '/v1/auth/ticket') {
      _json(req, {'ticket': 'tiket-123', 'ttl_seconds': 30});
    } else if (path == '/health') {
      _json(req, {'ok': true});
    } else if (path == '/v1/sessions') {
      _json(req, {
        'sessions': [
          {'id': 's1', 'title': 'demo'},
          {'id': 's2', 'title': 'lain'},
        ],
      });
    } else if (path == '/v1/messages') {
      if (failMessagesWith500) {
        _json(req, {'error': {'code': 'boom', 'message': 'server rusak'}},
            status: 500);
        return;
      }
      final decoded = body.isEmpty ? const {} : jsonDecode(body) as Map;
      _json(req, {'text': 'balasan: ${decoded['text']}'});
    } else if (path == '/flaky') {
      flakyHits++;
      if (flakyHits == 1) {
        _json(req, {'boom': true}, status: 503);
      } else {
        _json(req, {'ok': true});
      }
    } else if (path == '/v1/missing') {
      _json(req, {'error': {'code': 'not_found', 'message': 'hilang'}},
          status: 404);
    } else if (path == '/slow-body') {
      req.response.headers.contentType = ContentType.json;
      req.response.write('{"partial":');
      await req.response.flush();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      req.response.write('"done":true}');
      await req.response.close();
    } else if (path == '/large-body') {
      req.response.headers.contentType = ContentType.json;
      req.response.add(List<int>.filled(1024 * 1024, 0x41));
      await req.response.close();
    } else if (path == '/v1/chat/completions') {
      _json(req, {
        'id': 'chatcmpl-1',
        'choices': [
          {'message': {'role': 'assistant', 'content': body}},
        ],
      });
    } else {
      _json(req, {'error': {'code': 'not_found', 'message': 'no route'}},
          status: 404);
    }
  }

  setUp(() async {
    received.clear();
    failMessagesWith500 = false;
    flakyHits = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(handle, cancelOnError: false);
    client = TikoClient(
      baseUrl: Uri.parse('http://127.0.0.1:${server.port}'),
      apiKey: 'kunci-rahasia',
      maxRetries: 2,
    );
  });

  tearDown(() async {
    client.close();
    await server.close(force: true);
  });

  test('health mengirim Bearer dan parse JSON', () async {
    final res = await client.system.health();
    expect(res, {'ok': true});
    expect(received.single.authorization, 'Bearer kunci-rahasia');
  });

  test('sessions.list mengembalikan daftar ter-tipe', () async {
    final sessions = await client.sessions.list();
    expect(sessions, hasLength(2));
    expect(sessions.first['id'], 's1');
  });

  test('messages.send mengirim body dan idempotency key', () async {
    final res = await client.messages.send(
      'halo',
      idempotencyKey: 'idem-1',
    );
    expect(res['text'], 'balasan: halo');
    final req = received.single;
    expect(req.idempotencyKey, 'idem-1');
    final body = jsonDecode(req.body) as Map;
    expect(body['text'], 'halo');
    expect(body['session_key'], 'sdk:default');
  });

  test('404 dipetakan ke ApiException dengan kode server', () async {
    await expectLater(
      client.get('/v1/missing'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 404)
            .having((e) => e.code, 'code', 'not_found'),
      ),
    );
  });

  test('GET di-retry pada 503 lalu sukses', () async {
    final res = await client.get('/flaky');
    expect(res, {'ok': true});
    expect(flakyHits, 2);
  });

  test('POST tanpa idempotency key tidak di-retry', () async {
    failMessagesWith500 = true;
    await expectLater(
      client.messages.send('halo'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 500)
            .having((e) => e.code, 'code', 'boom'),
      ),
    );
    expect(received, hasLength(1));
  });

  test('connectStream menukar Bearer dengan tiket dan menerima event',
      () async {
    print('WS-TEST: sebelum connectStream');
    final stream = await client.connectStream().timeout(
          const Duration(seconds: 8),
          onTimeout: () => throw TimeoutException('WS-DIAG: connectStream hang'),
        );
    print('WS-TEST: connectStream selesai');
    stream.send({'ping': 1});
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final event = await stream.events.first.timeout(
      const Duration(seconds: 5),
      onTimeout: () => throw TimeoutException('WS-DIAG: events.first hang — hello tidak diterima'),
    );
    print('WS-TEST: event diterima: ${event.keys.toList()}');
    expect(event['type'], 'hello');
    final ticketReq = received.first;
    expect(ticketReq.path, '/v1/auth/ticket');
    expect(ticketReq.authorization, 'Bearer kunci-rahasia');
    await stream.close().timeout(
      const Duration(seconds: 5),
      onTimeout: () => throw TimeoutException('WS-DIAG: close hang'),
    );
    print('WS-TEST: close selesai');
  });


  test('timeout membatasi body yang macet setelah header HTTP diterima', () async {
    client.close();
    client = TikoClient(
      baseUrl: Uri.parse('http://127.0.0.1:${server.port}'),
      apiKey: 'kunci-rahasia',
      timeout: const Duration(milliseconds: 120),
      maxRetries: 0,
    );

    final watch = Stopwatch()..start();
    await expectLater(
      client.get('/slow-body'),
      throwsA(isA<TimeoutException>()),
    );
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('body yang melampaui batas dibatalkan tanpa drain sisa respons', () async {
    client.close();
    client = TikoClient(
      baseUrl: Uri.parse('http://127.0.0.1:${server.port}'),
      apiKey: 'kunci-rahasia',
      timeout: const Duration(seconds: 2),
      maxRetries: 0,
      maxOutputBytes: 64,
    );

    await expectLater(
      client.get('/large-body'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.code, 'code', 'response_too_large'),
      ),
    );
  });

  test('chat.completions meneruskan body OpenAI apa adanya', () async {
    final res = await client.chat.completions({
      'model': 'tiko-agent',
      'messages': [
        {'role': 'user', 'content': 'hai'},
      ],
    });
    expect(res['id'], 'chatcmpl-1');
  });
}

class RequestRecord {
  RequestRecord({
    required this.method,
    required this.path,
    required this.authorization,
    required this.idempotencyKey,
    required this.body,
  });

  final String method;
  final String path;
  final String? authorization;
  final String? idempotencyKey;
  final String body;
}

void _json(HttpRequest req, Object body, {int status = 200}) {
  req.response.statusCode = status;
  req.response.headers.contentType = ContentType.json;
  req.response.write(jsonEncode(body));
  req.response.close();
}
