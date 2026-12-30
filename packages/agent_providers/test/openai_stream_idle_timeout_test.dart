import 'dart:async';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

/// Client palsu yang mengembalikan response 200 dengan stream yang TIDAK
/// pernah mengirim chunk dan TIDAK pernah ditutup — mensimulasikan provider
/// yang macet di tengah streaming tanpa melibatkan socket.
class _HangingClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final controller = StreamController<List<int>>();
    return http.StreamedResponse(controller.stream, 200);
  }
}

/// Idle timeout streaming: provider yang tidak mengirim chunk SSE dalam
/// [idleTimeout] harus menghasilkan LlmError berkode `stream_idle_timeout`
/// (deskriptif + saran config), bukan TimeoutException mentah Dart SDK
/// ("No stream event").
void main() {
  group('OpenAiCompatProvider stream idle timeout', () {
    test('idle timeout jadi LlmError stream_idle_timeout', () async {
      final p = OpenAiCompatProvider(
        id: 'ollama_local',
        baseUrl: 'http://127.0.0.1:11434/v1',
        model: 'm',
        httpClient: _HangingClient(),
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
        baseUrl: 'http://127.0.0.1:11434/v1',
        model: 'm',
        httpClient: _HangingClient(),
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
      // Harus selesai dalam hitungan ratusan ms, bukan 3 menit.
      expect(sw.elapsed.inSeconds, lessThan(10));
    });
  });
}
