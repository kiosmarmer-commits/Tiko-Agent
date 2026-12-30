import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// Paritas lintas transport: setiap keluarga API (Anthropic Messages,
/// Gemini generateContent, Bedrock Converse) harus mendukung tool calling,
/// streaming (bila diiklankan), reasoning (effort → bentuk wire native),
/// dan mapping hasil tool yang simetris dengan transport OpenAI-compat.
void main() {
  group('AnthropicProvider', () {
    test('non-stream: tools dikirim sebagai input_schema + tool_use diparse',
        () async {
      Map<String, dynamic>? captured;
      final client = MockClient((req) async {
        captured = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'content': [
              {'type': 'text', 'text': 'cek cuaca'},
              {
                'type': 'tool_use',
                'id': 'toolu_1',
                'name': 'get_weather',
                'input': {'city': 'Jakarta'},
              },
            ],
            'usage': {'input_tokens': 11, 'output_tokens': 7},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final p = AnthropicProvider(apiKey: 'k', httpClient: client);
      final events = await p
          .chat(const ChatRequest(
            messages: [
              ChatMessage(role: 'user', content: 'cuaca jakarta?'),
              ChatMessage(
                role: 'assistant',
                content: '',
                toolCalls: [
                  ToolCall(
                    id: 'toolu_0',
                    name: 'get_weather',
                    args: {'city': 'Jakarta'},
                  ),
                ],
              ),
              ChatMessage(
                role: 'tool',
                content: '28C cerah',
                toolCallId: 'toolu_0',
                name: 'get_weather',
              ),
            ],
            tools: [
              ToolSpec(
                name: 'get_weather',
                description: 'Cuaca kota',
                inputSchema: {
                  'type': 'object',
                  'properties': {
                    'city': {'type': 'string'},
                  },
                },
              ),
            ],
            stream: false,
          ))
          .toList();

      expect(captured!['stream'], false);
      expect(
        (captured!['tools'] as List).single as Map<String, dynamic>,
        containsPair('name', 'get_weather'),
      );
      final messages = captured!['messages'] as List<dynamic>;
      final assistant = messages[1] as Map<String, dynamic>;
      expect(
        (assistant['content'] as List).first,
        {
          'type': 'tool_use',
          'id': 'toolu_0',
          'name': 'get_weather',
          'input': {'city': 'Jakarta'},
        },
      );
      final toolResult = messages[2] as Map<String, dynamic>;
      expect(toolResult['role'], 'user');
      expect(
        (toolResult['content'] as List).first,
        {
          'type': 'tool_result',
          'tool_use_id': 'toolu_0',
          'content': [
            {'type': 'text', 'text': '28C cerah'},
          ],
        },
      );
      final calls = events.whereType<LlmToolCall>().toList();
      expect(calls, hasLength(1));
      expect(calls.single.call.name, 'get_weather');
      expect(calls.single.call.args, {'city': 'Jakarta'});
      final usage = events.whereType<LlmUsage>().single;
      expect(usage.usage.total, 18);
      expect(events.whereType<LlmDone>(), isNotEmpty);
    });

    test('streaming SSE: text + tool_use input_json_delta di-flush', () async {
      final bodies = <Map<String, dynamic>>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        bodies.add(
          jsonDecode(await utf8.decoder.bind(req).join())
              as Map<String, dynamic>,
        );
        req.response.headers.contentType =
            ContentType('text', 'event-stream');
        const events = [
          {'type': 'message_start', 'message': {'usage': {'input_tokens': 5}}},
          {
            'type': 'content_block_start',
            'index': 0,
            'content_block': {'type': 'text'},
          },
          {
            'type': 'content_block_delta',
            'index': 0,
            'delta': {'type': 'text_delta', 'text': 'halo'},
          },
          {
            'type': 'content_block_start',
            'index': 1,
            'content_block': {
              'type': 'tool_use',
              'id': 'toolu_9',
              'name': 'get_weather',
            },
          },
          {
            'type': 'content_block_delta',
            'index': 1,
            'delta': {'type': 'input_json_delta', 'partial_json': '{"city"'},
          },
          {
            'type': 'content_block_delta',
            'index': 1,
            'delta': {'type': 'input_json_delta', 'partial_json': ':"Bali"}'},
          },
          {'type': 'content_block_stop', 'index': 0},
          {'type': 'content_block_stop', 'index': 1},
          {
            'type': 'message_delta',
            'delta': {'stop_reason': 'tool_use'},
            'usage': {'output_tokens': 9},
          },
          {'type': 'message_stop'},
        ];
        for (final e in events) {
          req.response.write('data: ${jsonEncode(e)}\n\n');
        }
        await req.response.close();
      }, onError: (Object _) {});
      addTearDown(() => server.close(force: true));

      final p = AnthropicProvider(
        apiKey: 'k',
        baseUrl: 'http://127.0.0.1:${server.port}',
      );
      final events = await p
          .chat(const ChatRequest(
            messages: [ChatMessage(role: 'user', content: 'cuaca bali?')],
            stream: true,
          ))
          .toList();

      expect(bodies.single['stream'], true);
      expect(
        events.whereType<LlmTextDelta>().map((e) => e.delta).join(),
        'halo',
      );
      final call = events.whereType<LlmToolCall>().single.call;
      expect(call.id, 'toolu_9');
      expect(call.name, 'get_weather');
      expect(call.args, {'city': 'Bali'});
      final usage = events.whereType<LlmUsage>().single;
      expect(usage.usage.prompt, 5);
      expect(usage.usage.completion, 9);
      final done = events.whereType<LlmDone>().single;
      expect(done.finishReason, 'tool_use');
    });

    test('toolChoice required/nama/none → tool_choice Anthropic', () async {
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((req) async {
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response(
          jsonEncode({
            'content': [
              {'type': 'text', 'text': 'ok'},
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final p = AnthropicProvider(apiKey: 'k', httpClient: client);
      const tools = [
        ToolSpec(name: 'get_weather', description: 'x', inputSchema: {}),
      ];
      Future<void> send(String? choice) => p
          .chat(ChatRequest(
            messages: const [ChatMessage(role: 'user', content: 'hai')],
            tools: tools,
            toolChoice: choice,
            stream: false,
          ))
          .toList();
      await send('required');
      expect(bodies[0]['tool_choice'], {'type': 'any'});
      await send('get_weather');
      expect(bodies[1]['tool_choice'], {'type': 'tool', 'name': 'get_weather'});
      await send('none');
      expect(bodies[2].containsKey('tool_choice'), isFalse);
    });

    test('discoverModels: pagination next_page digabung', () async {
      var page = 0;
      final client = MockClient((req) async {
        page++;
        if (page == 1) {
          expect(req.url.queryParameters.containsKey('page'), isFalse);
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 'claude-1'},
              ],
              'has_more': true,
              'next_page': 'p2',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        expect(req.url.queryParameters['page'], 'p2');
        return http.Response(
          jsonEncode({
            'data': [
              {'id': 'claude-2'},
            ],
            'has_more': false,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final p = AnthropicProvider(apiKey: 'k', httpClient: client);
      expect(await p.discoverModels(), ['claude-1', 'claude-2']);
    });

    test('reasoning effort → thinking budget + temperature 1', () async {
      Map<String, dynamic>? captured;
      final client = MockClient((req) async {
        captured = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'content': [
              {'type': 'text', 'text': 'ok'},
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final p = AnthropicProvider(
        apiKey: 'k',
        httpClient: client,
        thinkingEnabled: true,
      );
      await p
          .chat(const ChatRequest(
            messages: [ChatMessage(role: 'user', content: 'hai')],
            reasoningEffort: 'high',
            stream: false,
          ))
          .toList();
      expect(captured!['thinking'], {
        'type': 'enabled',
        'budget_tokens': 16000,
      });
      expect(captured!['temperature'], 1);
      expect(captured!['max_tokens'], 16000 + 4096);
    });
  });

  group('GeminiProvider', () {
    test('non-stream: functionDeclarations + functionCall diparse', () async {
      Map<String, dynamic>? captured;
      final client = MockClient((req) async {
        captured = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'functionCall': {
                        'name': 'get_weather',
                        'args': {'city': 'Jakarta'},
                      },
                    },
                  ],
                },
              },
            ],
            'usageMetadata': {
              'promptTokenCount': 10,
              'candidatesTokenCount': 4,
              'totalTokenCount': 14,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final p = GeminiProvider(apiKey: 'k', httpClient: client);
      final events = await p
          .chat(const ChatRequest(
            messages: [
              ChatMessage(role: 'user', content: 'cuaca?'),
              ChatMessage(
                role: 'assistant',
                content: '',
                toolCalls: [
                  ToolCall(id: 'c1', name: 'get_weather', args: {}),
                ],
              ),
              ChatMessage(
                role: 'tool',
                content: '28C cerah',
                toolCallId: 'c1',
                name: 'get_weather',
              ),
            ],
            tools: [
              ToolSpec(
                name: 'get_weather',
                description: 'Cuaca kota',
                inputSchema: {'type': 'object'},
              ),
            ],
            stream: false,
          ))
          .toList();

      final body = captured!;
      final decl =
          (((body['tools'] as List).first
                  as Map<String, dynamic>)['functionDeclarations']
              as List)
          .single as Map<String, dynamic>;
      expect(decl['name'], 'get_weather');
      final contents = body['contents'] as List<dynamic>;
      final modelTurn = contents[1] as Map<String, dynamic>;
      expect(modelTurn['role'], 'model');
      expect(
        (modelTurn['parts'] as List).single,
        {
          'functionCall': {'name': 'get_weather', 'args': {}},
        },
      );
      final toolTurn = contents[2] as Map<String, dynamic>;
      expect(
        (toolTurn['parts'] as List).single,
        {
          'functionResponse': {
            'name': 'get_weather',
            'response': {'result': '28C cerah'},
          },
        },
      );
      final call = events.whereType<LlmToolCall>().single.call;
      expect(call.name, 'get_weather');
      expect(call.args, {'city': 'Jakarta'});
      expect(events.whereType<LlmUsage>().single.usage.total, 14);
      expect(events.whereType<LlmDone>(), isNotEmpty);
    });

    test('system message → systemInstruction, bukan contents', () async {
      Map<String, dynamic>? captured;
      final client = MockClient((req) async {
        captured = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'ok'},
                  ],
                },
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final p = GeminiProvider(apiKey: 'k', httpClient: client);
      await p
          .chat(const ChatRequest(
            messages: [
              ChatMessage(role: 'system', content: 'kamu asisten'),
              ChatMessage(role: 'user', content: 'hai'),
            ],
            stream: false,
          ))
          .toList();
      expect(
        captured!['systemInstruction'],
        {
          'parts': [
            {'text': 'kamu asisten'},
          ],
        },
      );
      expect(captured!['contents'], hasLength(1));
    });

    test('streaming SSE streamGenerateContent?alt=sse', () async {
      final bodies = <Map<String, dynamic>>[];
      var path = '';
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        path = '${req.uri.path}?${req.uri.query}';
        bodies.add(
          jsonDecode(await utf8.decoder.bind(req).join())
              as Map<String, dynamic>,
        );
        req.response.headers.contentType =
            ContentType('text', 'event-stream');
        const chunks = [
          {
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'halo '},
                  ],
                },
              },
            ],
          },
          {
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'functionCall': {
                        'name': 'ping',
                        'args': {'x': 1},
                      },
                    },
                  ],
                },
              },
            ],
            'usageMetadata': {
              'promptTokenCount': 3,
              'candidatesTokenCount': 2,
              'totalTokenCount': 5,
            },
          },
        ];
        for (final c in chunks) {
          req.response.write('data: ${jsonEncode(c)}\n\n');
        }
        await req.response.close();
      }, onError: (Object _) {});
      addTearDown(() => server.close(force: true));

      final p = GeminiProvider(
        apiKey: 'k',
        baseUrl: 'http://127.0.0.1:${server.port}/v1beta',
      );
      final events = await p
          .chat(const ChatRequest(
            messages: [ChatMessage(role: 'user', content: 'hai')],
            stream: true,
          ))
          .toList();

      expect(path, contains(':streamGenerateContent'));
      expect(path, contains('alt=sse'));
      expect(bodies, hasLength(1));
      expect(
        events.whereType<LlmTextDelta>().map((e) => e.delta).join(),
        'halo ',
      );
      expect(events.whereType<LlmToolCall>().single.call.name, 'ping');
      expect(events.whereType<LlmUsage>().single.usage.total, 5);
      expect(events.whereType<LlmDone>(), isNotEmpty);
    });

    test('reasoning effort → thinkingConfig.thinkingBudget', () async {
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((req) async {
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'ok'},
                  ],
                },
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final p = GeminiProvider(apiKey: 'k', httpClient: client);
      Future<void> send(String? effort) => p
          .chat(ChatRequest(
            messages: const [ChatMessage(role: 'user', content: 'hai')],
            reasoningEffort: effort,
            stream: false,
          ))
          .toList();
      await send('low');
      await send('none');
      await send(null);
      Map<String, dynamic>? cfg(Map<String, dynamic> b) =>
          (b['generationConfig'] as Map<String, dynamic>?)?['thinkingConfig']
              as Map<String, dynamic>?;
      expect(cfg(bodies[0])?['thinkingBudget'], 1024);
      expect(cfg(bodies[1])?['thinkingBudget'], 0);
      expect(cfg(bodies[2]), isNull);
    });

    test('embed via embedContent model embedding terpisah', () async {
      var path = '';
      final client = MockClient((req) async {
        path = req.url.path;
        return http.Response(
          jsonEncode({
            'embedding': {'values': [0.1, 0.2, 0.3]},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final p = GeminiProvider(apiKey: 'k', httpClient: client);
      final vec = await p.embed('halo');
      expect(vec, [0.1, 0.2, 0.3]);
      expect(path, contains('text-embedding-004:embedContent'));
    });
  });

  group('BedrockProvider reasoning', () {
    test('effort → additionalModelRequestFields.thinking', () async {
      final bodies = <Map<String, dynamic>>[];
      final provider = BedrockProvider(
        id: 'bedrock',
        region: 'us-east-1',
        model: 'anthropic.claude-sonnet-4-20250514-v1:0',
        accessKeyId: 'AKIA-test',
        secretAccessKey: 'secret-test',
        thinkingEnabled: true,
        httpClient: _FakeClient((req) async {
          bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({
              'output': {
                'message': {
                  'content': [
                    {'text': 'ok'},
                  ],
                },
              },
              'stopReason': 'end_turn',
              'usage': {'inputTokens': 3, 'outputTokens': 2, 'totalTokens': 5},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      await provider
          .chat(const ChatRequest(
            messages: [ChatMessage(role: 'user', content: 'hai')],
            reasoningEffort: 'medium',
            stream: false,
          ))
          .toList();
      await provider
          .chat(const ChatRequest(
            messages: [ChatMessage(role: 'user', content: 'hai')],
            stream: false,
          ))
          .toList();

      final withThinking = bodies.first;
      expect(
        withThinking['additionalModelRequestFields'],
        {
          'thinking': {'type': 'enabled', 'budget_tokens': 8000},
        },
      );
      expect((withThinking['inferenceConfig'] as Map)['temperature'], 1);
      expect((withThinking['inferenceConfig'] as Map)['maxTokens'], 8000 + 4096);
      expect(bodies.last.containsKey('additionalModelRequestFields'), isFalse);
    });

    test('toolChoice auto → toolConfig.toolChoice', () async {
      Map<String, dynamic>? captured;
      final provider = BedrockProvider(
        id: 'bedrock',
        region: 'us-east-1',
        model: 'anthropic.claude-sonnet-4-20250514-v1:0',
        accessKeyId: 'AKIA-test',
        secretAccessKey: 'secret-test',
        httpClient: _FakeClient((req) async {
          captured = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'output': {
                'message': {
                  'content': [
                    {'text': 'ok'},
                  ],
                },
              },
              'stopReason': 'end_turn',
              'usage': {'inputTokens': 1, 'outputTokens': 1, 'totalTokens': 2},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      await provider
          .chat(const ChatRequest(
            messages: [ChatMessage(role: 'user', content: 'hai')],
            tools: [
              ToolSpec(name: 'get_weather', description: 'x', inputSchema: {}),
            ],
            toolChoice: 'auto',
            stream: false,
          ))
          .toList();
      final toolConfig = captured!['toolConfig'] as Map<String, dynamic>;
      expect(toolConfig['toolChoice'], {'auto': {}});
    });
  });

  group('ModelDiscovery adapter native', () {
    test('anthropic discoverModels: data[].id; fail-open saat 500', () async {
      var status = 200;
      final client = MockClient((req) async {
        expect(req.url.path, '/v1/models');
        expect(req.headers['x-api-key'], 'k');
        if (status >= 400) return http.Response('boom', status);
        return http.Response(
          jsonEncode({
            'data': [
              {'id': 'claude-a'},
              {'id': 'claude-b'},
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final p = AnthropicProvider(apiKey: 'k', httpClient: client);
      expect(await p.discoverModels(), ['claude-a', 'claude-b']);
      status = 500;
      expect(await p.discoverModels(), isEmpty);
    });

    test('gemini discoverModels: models[].name tanpa prefiks; fail-open',
        () async {
      var status = 200;
      final client = MockClient((req) async {
        expect(req.url.path, '/v1beta/models');
        expect(req.headers['x-goog-api-key'], 'k');
        expect(req.url.queryParameters.containsKey('key'), isFalse);
        if (status >= 400) return http.Response('boom', status);
        return http.Response(
          jsonEncode({
            'models': [
              {'name': 'models/gemini-2.0-flash'},
              {'name': 'models/gemini-1.5-pro'},
              {
                'name': 'models/text-embedding-004',
                'supportedGenerationMethods': ['embedContent'],
              },
              {
                'name': 'models/gemini-2.5-flash',
                'supportedGenerationMethods': ['generateContent'],
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final p = GeminiProvider(apiKey: 'k', httpClient: client);
      expect(await p.discoverModels(),
          ['gemini-2.0-flash', 'gemini-1.5-pro', 'gemini-2.5-flash']);
      status = 403;
      expect(await p.discoverModels(), isEmpty);
    });

    test('toolChoice none/nama → tool_config function_calling_config',
        () async {
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((req) async {
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'ok'},
                  ],
                },
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final p = GeminiProvider(apiKey: 'k', httpClient: client);
      const tools = [
        ToolSpec(name: 'get_weather', description: 'x', inputSchema: {}),
      ];
      Future<void> send(String? choice) => p
          .chat(ChatRequest(
            messages: const [ChatMessage(role: 'user', content: 'hai')],
            tools: tools,
            toolChoice: choice,
            stream: false,
          ))
          .toList();
      await send('none');
      expect(
        bodies[0]['tool_config'],
        {
          'function_calling_config': {'mode': 'NONE'},
        },
      );
      await send('get_weather');
      expect(
        bodies[1]['tool_config'],
        {
          'function_calling_config': {
            'mode': 'ANY',
            'allowed_function_names': ['get_weather'],
          },
        },
      );
    });

    test('provider native dengan listModels mengimplement ModelDiscovery',
        () {
      expect(DeepSeekProvider(apiKey: 'k'), isA<ModelDiscovery>());
      expect(MistralProvider(apiKey: 'k'), isA<ModelDiscovery>());
      expect(OpenRouterProvider(apiKey: 'k'), isA<ModelDiscovery>());
      expect(MiniMaxProvider(apiKey: 'k'), isA<ModelDiscovery>());
      expect(FireworksProvider(apiKey: 'k'), isA<ModelDiscovery>());
      expect(NovitaProvider(apiKey: 'k'), isA<ModelDiscovery>());
      expect(NousPortalProvider(apiKey: 'k'), isA<ModelDiscovery>());
    });
  });

  group('preset provider tambahan (OpenAI-compatible)', () {
    test('cohere, perplexity, cerebras tersedia', () {
      expect(findProviderPreset('cohere')!.baseUrl,
          'https://api.cohere.ai/compatibility/v1');
      expect(findProviderPreset('perplexity')!.baseUrl,
          'https://api.perplexity.ai');
      expect(
          findProviderPreset('cerebras')!.baseUrl, 'https://api.cerebras.ai/v1');
      for (final id in ['cohere', 'perplexity', 'cerebras']) {
        expect(findProviderPreset(id)!.transport, 'chat_completions');
      }
    });
  });
}

class _FakeClient extends http.BaseClient {
  _FakeClient(this.handler);
  final Future<http.Response> Function(http.Request) handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await handler(request as http.Request);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
    );
  }
}
