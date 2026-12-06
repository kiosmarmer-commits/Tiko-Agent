import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  group('TikoRemoteClient.chatStream (SSE)', () {
    late HttpServer server;
    late TikoRemoteClient client;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      client = TikoRemoteClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        token: 't',
      );
    });

    tearDown(() async {
      client; // tidak menyimpan koneksi persisten
      await server.close(force: true);
    });

    test('merelay delta, toolStart, tool trace, usage, dan jawaban final',
        () async {
      server.listen((req) async {
        req.response.headers.contentType =
            ContentType.parse('text/event-stream');
        const frames = [
          {'type': 'chat.status', 'state': 'running'},
          {'type': 'chat.delta', 'text': 'Has'},
          {'type': 'chat.delta', 'text': 'il 6'},
          {'type': 'chat.toolStart', 'call_id': 'c1', 'name': 'calc'},
          {
            'type': 'chat.tool',
            'call_id': 'c1',
            'name': 'calc',
            'is_error': false,
            'duration_ms': 12,
          },
          {'type': 'chat.usage', 'tokens': 42, 'prompt': 30, 'completion': 12},
          {'type': 'text', 'text': 'Hasil 6'},
          {'type': 'done', 'session': 'cli:remote'},
        ];
        for (final f in frames) {
          req.response.write('data: ${jsonEncode(f)}\n\n');
          await req.response.flush();
        }
        await req.response.close();
      });

      final deltas = <String>[];
      final toolStarts = <String>[];
      final statuses = <String>[];
      final res = await client.chatStream(
        'hitung',
        onTextDelta: deltas.add,
        onToolStart: toolStarts.add,
        onStatus: statuses.add,
      );

      expect(deltas.join(), 'Hasil 6');
      expect(toolStarts, ['calc']);
      expect(statuses, ['running']);
      expect(res.text, 'Hasil 6');
      expect(res.tokensUsed, 42);
      expect(res.promptTokens, 30);
      expect(res.completionTokens, 12);
      expect(res.toolTraces.length, 1);
      expect(res.toolTraces.first.name, 'calc');
      expect(res.toolTraces.first.isError, isFalse);
      expect(res.toolTraces.first.durationMs, 12);
    });

    test('frame error melempar HttpException dengan pesan daemon', () async {
      server.listen((req) async {
        req.response.headers.contentType =
            ContentType.parse('text/event-stream');
        req.response.write(
          'data: ${jsonEncode({'type': 'error', 'message': 'provider mati'})}\n\n',
        );
        await req.response.close();
      });

      await expectLater(
        client.chatStream('x'),
        throwsA(
          isA<HttpException>().having(
            (e) => e.message,
            'message',
            contains('provider mati'),
          ),
        ),
      );
    });

    test('data multibaris (baris data lanjutan) digabung; baris non-JSON dilewati',
        () async {
      server.listen((req) async {
        req.response.headers.contentType =
            ContentType.parse('text/event-stream');
        req.response.write('data: {"type": "chat.delta",\n');
        req.response.write('data:   "text": "potongan"}\n\n');
        req.response.write('data: bukan-json\n\n');
        req.response.write('data: {"type": "text",  "text": "potongan"}\n\n');
        req.response.write('data: {"type": "done"}\n\n');
        await req.response.close();
      });

      final deltas = <String>[];
      final res = await client.chatStream('x', onTextDelta: deltas.add);
      expect(res.text, 'potongan');
      expect(deltas, ['potongan']);
    });

    test('stream ditutup tanpa frame final melempar HttpException', () async {
      server.listen((req) async {
        req.response.headers.contentType =
            ContentType.parse('text/event-stream');
        req.response.write(
          'data: ${jsonEncode({'type': 'chat.status', 'state': 'running'})}\n\n',
        );
        await req.response.close();
      });

      await expectLater(
        client.chatStream('x'),
        throwsA(isA<HttpException>()),
      );
    });

    test('idle timeout: daemon diam > frameTimeout melempar HttpException',
        () async {
      server.listen((req) async {
        req.response.headers.contentType =
            ContentType.parse('text/event-stream');
        req.response.write(
          'data: ${jsonEncode({'type': 'chat.status', 'state': 'running'})}\n\n',
        );
        // Sengaja tidak mengirim frame lagi dan tidak menutup respons.
        await Future<void>.delayed(const Duration(seconds: 2));
        await req.response.close();
      });

      await expectLater(
        client.chatStream('x', frameTimeout: const Duration(milliseconds: 80)),
        throwsA(
          isA<HttpException>().having(
            (e) => e.message,
            'message',
            contains('idle timeout'),
          ),
        ),
      );
    });
  });

  group('TikoRemoteClient.cancelTurn (WS ticket B-08)', () {
    late HttpServer server;
    late TikoRemoteClient client;
    final receivedCancels = <Map<String, dynamic>>[];

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      client = TikoRemoteClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        token: 't',
      );
      server.listen((req) async {
        if (req.uri.path == '/v1/auth/ticket') {
          req.response.headers.contentType = ContentType.json;
          req.response.write(
            jsonEncode({'ticket': 'tk', 'ttl_seconds': 30}),
          );
          await req.response.close();
          return;
        }
        if (req.uri.path == '/v1/stream') {
          expect(req.uri.queryParameters['ticket'], 'tk');
          final ws = await WebSocketTransformer.upgrade(req);
          await for (final data in ws) {
            receivedCancels
                .add(Map<String, dynamic>.from(jsonDecode(data as String)));
            ws.add(jsonEncode({'type': 'cancel_ack', 'ok': true}));
          }
          return;
        }
        req.response.statusCode = 404;
        await req.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
      receivedCancels.clear();
    });

    test('mengirim frame cancel dan membaca cancel_ack ok', () async {
      final ok = await client.cancelTurn('cli:remote');
      expect(ok, isTrue);
      expect(receivedCancels.single['type'], 'cancel');
      expect(receivedCancels.single['session_key'], 'cli:remote');
    });
  });
}
