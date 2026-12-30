import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  group('OllamaNativeProvider tool calling', () {
    test('history assistant memuat tool_calls dan tool message tool_name',
        () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'message': {'role': 'assistant', 'content': 'ok'},
          }),
          200,
        );
      });
      final provider = OllamaNativeProvider(client: client);
      await provider
          .chat(
            ChatRequest(
              messages: [
                const ChatMessage(role: 'user', content: 'cuaca di Jakarta?'),
                ChatMessage(
                  role: 'assistant',
                  content: '',
                  toolCalls: [
                    ToolCall(
                      id: 'call_1',
                      name: 'get_weather',
                      args: const {'city': 'Jakarta'},
                    ),
                  ],
                ),
                const ChatMessage(
                  role: 'tool',
                  name: 'get_weather',
                  content: 'cerah',
                  toolCallId: 'call_1',
                ),
              ],
              tools: [
                ToolSpec(
                  name: 'get_weather',
                  description: 'Cek cuaca',
                  inputSchema: {
                    'type': 'object',
                    'properties': {'city': {'type': 'string'}},
                  },
                ),
              ],
              stream: false,
            ),
          )
          .toList();

      expect(captured, isNotNull);
      final body = jsonDecode(captured!.body) as Map<String, dynamic>;
      final messages = body['messages'] as List<dynamic>;
      final assistant = messages[1] as Map<String, dynamic>;
      final toolCalls = assistant['tool_calls'] as List<dynamic>?;
      expect(toolCalls, isNotNull);
      expect(toolCalls!.single['function']['name'], 'get_weather');
      expect(toolCalls.single['function']['arguments']['city'], 'Jakarta');
      final toolMsg = messages[2] as Map<String, dynamic>;
      expect(toolMsg['role'], 'tool');
      expect(toolMsg['tool_name'], 'get_weather');
      // Deklarasi tools ikut terkirim.
      final tools = body['tools'] as List<dynamic>;
      expect(tools.single['function']['name'], 'get_weather');
    });

    test('tool_calls tanpa id mendapat ID unik per indeks', () async {
      final client = MockClient((request) async => http.Response(
            jsonEncode({
              'message': {
                'role': 'assistant',
                'content': '',
                'tool_calls': [
                  {
                    'function': {
                      'name': 'calc',
                      'arguments': '{"expression":"1+1"}',
                    },
                  },
                  {
                    'function': {
                      'name': 'calc',
                      'arguments': '{"expression":"2+2"}',
                    },
                  },
                ],
              },
            }),
            200,
          ));
      final provider = OllamaNativeProvider(client: client);
      final events = await provider
          .chat(
            const ChatRequest(
              messages: [ChatMessage(role: 'user', content: 'hitung')],
              stream: false,
            ),
          )
          .toList();

      final calls = events.whereType<LlmToolCall>().map((e) => e.call).toList();
      expect(calls, hasLength(2));
      expect(calls[0].id, isNot(calls[1].id));
      expect(calls[0].args['expression'], '1+1');
      expect(calls[1].args['expression'], '2+2');
    });
  });
}
