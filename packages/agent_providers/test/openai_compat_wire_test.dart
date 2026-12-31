import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

const _request = ChatRequest(
  messages: [
    ChatMessage(role: 'user', content: 'hitung 1+1'),
    ChatMessage(
      role: 'assistant',
      content: '',
      toolCalls: [
        ToolCall(id: 'call-1', name: 'calc', args: {'expression': '1+1'}),
      ],
    ),
    ChatMessage(
      role: 'tool',
      content: '2',
      toolCallId: 'call-1',
      name: 'calc',
    ),
  ],
  tools: [
    ToolSpec(
      name: 'calc',
      description: 'Evaluasi aritmetika',
      inputSchema: {
        'type': 'object',
        'properties': {'expression': {'type': 'string'}},
        'required': ['expression'],
      },
    ),
  ],
  toolChoice: 'required',
);

final _providers = <String, LlmProvider Function(http.Client)>{
  'actual': (client) => ActualComputerProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'ai_gateway': (client) => AiGatewayProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'alibaba': (client) => AlibabaDashScopeProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'arcee': (client) => ArceeProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'commandcode': (client) => CommandCodeProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'deepseek': (client) => DeepSeekProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'fireworks': (client) => FireworksProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'gmi': (client) => GMIProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'huggingface': (client) => HuggingFaceProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'kilocode': (client) => KiloCodeProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'kimi': (client) => KimiProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'langchain_gateway': (client) => LangChainGatewayProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'minimax': (client) => MiniMaxProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'mistral': (client) => MistralProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'nebius': (client) => NebiusProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'nous_portal': (client) => NousPortalProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'novita': (client) => NovitaProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'opencode_go': (client) => OpenCodeGoProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'opencode_zen': (client) => OpenCodeZenProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'openrouter': (client) => OpenRouterProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'ramprouter': (client) => RampRouterProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'tokenhub': (client) => TokenHubProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'tokenplan': (client) => TokenPlanProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'xiaomi_mimo': (client) => XiaomiMimoProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
  'zai': (client) => ZaiProvider(
    apiKey: 'k',
    baseUrl: 'http://127.0.0.1',
    httpClient: client,
  ),
};

void main() {
  for (final entry in _providers.entries) {
    test('${entry.key} mengirim tools dan korelasi tool result', () async {
      Map<String, dynamic>? captured;
      final client = MockClient((request) async {
        captured = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          'data: {"choices":[{"delta":{"content":"ok"}}]}\n\n'
          'data: [DONE]\n\n',
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      });

      await entry.value(client).chat(_request).toList();

      final body = captured!;
      final tools = body['tools'] as List<dynamic>;
      expect(tools, hasLength(1));
      final function = (tools.single as Map<String, dynamic>)['function'];
      expect(function['name'], 'calc');
      expect(function['parameters']['required'], ['expression']);
      expect(body['tool_choice'], 'required');

      final messages = body['messages'] as List<dynamic>;
      final assistant = messages[1] as Map<String, dynamic>;
      final calls = assistant['tool_calls'] as List<dynamic>;
      expect(calls, hasLength(1));
      expect(calls.single['id'], 'call-1');
      final toolMessage = messages[2] as Map<String, dynamic>;
      expect(toolMessage['role'], 'tool');
      expect(toolMessage['tool_call_id'], 'call-1');
      expect(toolMessage['name'], 'calc');
      expect(toolMessage['content'], '2');
    });
  }

  test('MiniMax membaca tool_calls modern dan function_calls legacy', () async {
    for (final field in ['tool_calls', 'function_calls']) {
      final call = field == 'tool_calls'
          ? {
              'index': 0,
              'id': 'call-modern',
              'function': {
                'name': 'calc',
                'arguments': '{"expression":"2+2"}',
              },
            }
          : {
              'index': 0,
              'id': 'call-legacy',
              'name': 'calc',
              'arguments': '{"expression":"2+2"}',
            };
      String? requestPath;
      final client = MockClient((request) async {
        requestPath = request.url.path;
        return http.Response(
          'data: ${jsonEncode({
            'choices': [
              {'delta': {field: [call]}},
            ],
          })}\n\n'
          'data: [DONE]\n\n',
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      });
      final provider = MiniMaxProvider(
        apiKey: 'k',
        baseUrl: 'http://127.0.0.1/v1',
        httpClient: client,
      );

      final events = await provider.chat(const ChatRequest(
        messages: [ChatMessage(role: 'user', content: 'hitung')],
      )).toList();

      expect(requestPath, '/v1/chat/completions');
      final calls = events.whereType<LlmToolCall>().toList();
      expect(calls, hasLength(1));
      expect(calls.single.call.args, {'expression': '2+2'});
      expect(calls.single.call.id, field == 'tool_calls' ? 'call-modern' : 'call-legacy');
    }
  });
}
