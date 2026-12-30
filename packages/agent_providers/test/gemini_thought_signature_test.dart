import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

const _sig = 'signatura-thought-abc123';

Map<String, dynamic> _functionCallResponse() => {
      'candidates': [
        {
          'content': {
            'role': 'model',
            'parts': [
              {
                'functionCall': {
                  'name': 'default_api:schedule_job',
                  'args': {'cron': '0 9 * * *'},
                },
                'thoughtSignature': _sig,
              },
            ],
          },
        },
      ],
    };

void main() {
  group('Gemini thoughtSignature function call', () {
    test('parse: signature part-level tersimpan di ToolCall', () async {
      final client = MockClient(
        (request) async => http.Response(
          jsonEncode(_functionCallResponse()),
          200,
        ),
      );
      final provider = GeminiProvider(apiKey: 'test-key', httpClient: client);

      final events = await provider
          .chat(
            const ChatRequest(
              messages: [ChatMessage(role: 'user', content: 'jadwalkan')],
              stream: false,
            ),
          )
          .toList();

      final toolCallEvent = events.whereType<LlmToolCall>().single;
      expect(toolCallEvent.call.name, 'default_api:schedule_job');
      expect(toolCallEvent.call.thoughtSignature, _sig);
    });

    test('build: signature dikembalikan di part functionCall follow-up', () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode(_functionCallResponse()), 200);
      });
      final provider = GeminiProvider(apiKey: 'test-key', httpClient: client);

      await provider
          .chat(
            ChatRequest(
              messages: [
                const ChatMessage(role: 'user', content: 'jadwalkan jam 9'),
                ChatMessage(
                  role: 'assistant',
                  content: '',
                  toolCalls: [
                    ToolCall(
                      id: 'call_1',
                      name: 'default_api:schedule_job',
                      args: const {'cron': '0 9 * * *'},
                      thoughtSignature: _sig,
                    ),
                  ],
                ),
                const ChatMessage(
                  role: 'tool',
                  name: 'default_api:schedule_job',
                  content: '{"ok":true}',
                ),
              ],
              stream: false,
            ),
          )
          .toList();

      expect(captured, isNotNull);
      final body = jsonDecode(captured!.body) as Map<String, dynamic>;
      final contents = body['contents'] as List<dynamic>;
      final modelContent = contents
          .whereType<Map<String, dynamic>>()
          .firstWhere((c) => c['role'] == 'model');
      final parts = modelContent['parts'] as List<dynamic>;
      final fnPart = parts
          .whereType<Map<String, dynamic>>()
          .firstWhere((p) => p.containsKey('functionCall'));
      expect(fnPart['thoughtSignature'], _sig);
      expect(fnPart['functionCall']['name'], 'default_api:schedule_job');
    });

    test('serialisasi ToolCall mempertahankan thoughtSignature', () {
      final call = ToolCall(
        id: 'call_1',
        name: 'tool',
        args: const {},
        thoughtSignature: _sig,
      );
      final restored = ToolCall.fromJson(call.toJson());
      expect(restored.thoughtSignature, _sig);
    });
  });
}
