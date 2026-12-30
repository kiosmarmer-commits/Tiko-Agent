import 'dart:async';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:test/test.dart';

/// Idle timeout streaming: provider yang tidak mengirim chunk SSE dalam
/// [idleTimeout] harus menghasilkan LlmError berkode `stream_idle_timeout`
/// (deskriptif + saran config), bukan TimeoutException mentah Dart SDK
/// ("No stream event").
void main() {
  group('OpenAiCompatProvider stream idle timeout', () {
    late HttpServer server;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      // Terima request, kirim header 200, lalu GANTUNG: tidak ada chunk,
      // koneksi tetap terbuka — mensimulasikan model yang lambat/macet.
      server.listen((req) async {
        await req.drain<void>();
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType('text', 'event-stream');
        await req.response.flush();
        // Sengaja tidak menulis chunk dan tidak menutup response.
      });
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test('idle timeout jadi LlmError stream_idle_timeout', () async {
      final p = OpenAiCompatProvider(
        id: 'ollama_local',
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        model: 'm',
        idleTimeout: const Duration(milliseconds: 150),
      );
      final events = await p
          .chat(
            const ChatRequest(
              messages: [ChatMessage(role: 'user', content: 'halo')],
              stream: true,
            ),
          )
          .toList();

      final errors = events.whereType<LlmError>().toList(growable: false);
      expect(errors, hasLength(1));
      expect(errors.first.code, 'stream_idle_timeout');
      expect(errors.first.message, contains('stream idle timeout'));
      expect(errors.first.message, contains('stream_idle_timeout_sec'));
    });

    test('idle timeout kustom dihormati (bukan default 3 menit)', () async {
      final p = OpenAiCompatProvider(
        id: 'ollama_local',
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        model: 'm',
        idleTimeout: const Duration(milliseconds: 150),
      );
      final sw = Stopwatch()..start();
      await p
          .chat(
            const ChatRequest(
              messages: [ChatMessage(role: 'user', content: 'halo')],
              stream: true,
            ),
          )
          .drain<void>();
      sw.stop();
      // Harus gagal dalam hitungan ratusan ms, bukan 3 menit.
      expect(sw.elapsed.inSeconds, lessThan(10));
    });
  });
}
