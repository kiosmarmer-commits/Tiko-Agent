import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:test/test.dart';

void main() {
  group('OpenAiCompatProvider stream prematur', () {
    test('stream tanpa [DONE] tetap flush tool call + LlmDone', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        await utf8.decoder.bind(req).join();
        req.response.headers.contentType = ContentType('text', 'event-stream');
        req.response.write(
          'data: ${jsonEncode({
            'choices': [
              {
                'delta': {
                  'tool_calls': [
                    {
                      'index': 0,
                      'id': 'call_1',
                      'function': {'name': 'get_weather'},
                    },
                  ],
                },
              },
            ],
          })}\n\n',
        );
        req.response.write(
          'data: ${jsonEncode({
            'choices': [
              {
                'delta': {
                  'tool_calls': [
                    {
                      'index': 0,
                      'function': {'arguments': '{"kota":"Bandung"}'},
                    },
                  ],
                },
              },
            ],
          })}\n\n',
        );
        // Tidak ada `data: [DONE]` — koneksi langsung ditutup.
        await req.response.close();
      });

      final p = OpenAiCompatProvider(
        id: 'mock',
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        model: 'm',
      );
      final events = await p
          .chat(
            const ChatRequest(
              messages: [ChatMessage(role: 'user', content: 'cuaca')],
              stream: true,
            ),
          )
          .toList();

      await server.close(force: true);

      final toolCalls = events.whereType<LlmToolCall>().toList(growable: false);
      expect(
        toolCalls,
        hasLength(1),
        reason:
            'tool call utuh harus tetap terkirim meski sentinel '
            '[DONE] tidak pernah dikirim',
      );
      expect(toolCalls.first.call.name, 'get_weather');
      expect(toolCalls.first.call.args, {'kota': 'Bandung'});
      expect(
        events.last,
        isA<LlmDone>(),
        reason: 'konsumen harus menerima penanda akhir stream',
      );
    });
  });

  group('FallbackLlmProvider.embed', () {
    test('provider yang melempar tidak mematahkan chain embed', () async {
      final ok = _StaticEmbedProvider('ok', [0.1, 0.2]);
      final chain = FallbackLlmProvider([_ThrowingEmbedProvider('bad'), ok]);
      final v = await chain.embed('teks');
      expect(
        v,
        [0.1, 0.2],
        reason:
            'doc: tries providers in order until '
            'one succeeds — embed harus konsisten dengan chat',
      );
      expect(ok.embedCalls, 1);
    });
  });
}

class _ThrowingEmbedProvider implements LlmProvider {
  _ThrowingEmbedProvider(this.pid);

  final String pid;

  @override
  String get id => pid;

  @override
  Capabilities get capabilities => const Capabilities();

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    yield const LlmError('down');
  }

  @override
  Future<List<double>> embed(String text) async {
    throw StateError('embed down');
  }
}

class _StaticEmbedProvider implements LlmProvider {
  _StaticEmbedProvider(this.pid, this.vector);

  final String pid;
  final List<double> vector;
  int embedCalls = 0;

  @override
  String get id => pid;

  @override
  Capabilities get capabilities => const Capabilities();

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    yield const LlmDone();
  }

  @override
  Future<List<double>> embed(String text) async {
    embedCalls++;
    return vector;
  }
}
