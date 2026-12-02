import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

http.Response _sse(List<String> chunks) => http.Response(
      [
        for (final c in chunks) 'data: $c\n\n',
        'data: [DONE]\n\n',
      ].join(),
      200,
      headers: {'content-type': 'text/event-stream'},
    );

void main() {
  test('fail-closed tanpa token: LlmError missing_token', () async {
    final p = HuggingFaceProvider(
      apiKey: '',
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );
    final events = await p
        .chat(const ChatRequest(
          messages: [ChatMessage(role: 'user', content: 'ping')],
        ))
        .toList();
    final err = events.whereType<LlmError>().toList();
    expect(err, hasLength(1));
    expect(err.single.code, 'missing_token');
  });

  test('id, capabilities, dan embed stub', () {
    final p = HuggingFaceProvider(
      apiKey: 'hf-test',
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );
    expect(p.id, 'huggingface');
    expect(p.capabilities.streaming, isTrue);
    expect(p.capabilities.toolCalling, isTrue);
    expect(p.embed('teks'), completion(isEmpty));
  });

  test('chat streaming: POST router HF + parse delta', () async {
    final requests = <http.Request>[];
    final p = HuggingFaceProvider(
      apiKey: 'hf-test',
      model: 'meta-llama/Llama-3.1-8B-Instruct',
      baseUrl: 'https://router.huggingface.test/v1',
      httpClient: MockClient((req) async {
        requests.add(req);
        return _sse([
          jsonEncode({
            'choices': [
              {
                'delta': {'content': 'Halo '},
              },
            ],
          }),
          jsonEncode({
            'choices': [
              {
                'delta': {'content': 'dari HF!'},
              },
            ],
          }),
        ]);
      }),
    );
    final events = await p
        .chat(const ChatRequest(
          messages: [ChatMessage(role: 'user', content: 'ping')],
        ))
        .toList();
    expect(requests.single.url.toString(),
        'https://router.huggingface.test/v1/chat/completions');
    expect(requests.single.headers['Authorization'], 'Bearer hf-test');
    final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
    expect(body['model'], 'meta-llama/Llama-3.1-8B-Instruct');
    expect(body['stream'], isTrue);
    final text = events.whereType<LlmTextDelta>().map((e) => e.delta).join();
    expect(text, 'Halo dari HF!');
    expect(events.whereType<LlmUsage>(), isNotEmpty);
  });

  test('chat streaming: tool_calls diparse', () async {
    final p = HuggingFaceProvider(
      apiKey: 'hf-test',
      baseUrl: 'https://router.huggingface.test/v1',
      httpClient: MockClient((_) async => _sse([
            jsonEncode({
              'choices': [
                {
                  'delta': {
                    'tool_calls': [
                      {
                        'id': 'call-1',
                        'function': {
                          'name': 'read_file',
                          'arguments': '{"path": "a.txt"}',
                        },
                      },
                    ],
                  },
                },
              ],
            }),
          ])),
    );
    final events = await p
        .chat(const ChatRequest(
          messages: [ChatMessage(role: 'user', content: 'baca file')],
        ))
        .toList();
    final calls = events.whereType<LlmToolCall>().toList();
    expect(calls, hasLength(1));
    expect(calls.single.call.name, 'read_file');
    expect(calls.single.call.args, {'path': 'a.txt'});
  });

  test('HTTP 401 -> LlmError dengan kode status', () async {
    final p = HuggingFaceProvider(
      apiKey: 'bad',
      baseUrl: 'https://router.huggingface.test/v1',
      httpClient: MockClient((_) async => http.Response('unauthorized', 401)),
    );
    final events = await p
        .chat(const ChatRequest(
          messages: [ChatMessage(role: 'user', content: 'x')],
        ))
        .toList();
    final err = events.whereType<LlmError>().single;
    expect(err.code, '401');
  });

  test('listModels: parse data[].id dan skip id kosong', () async {
    final p = HuggingFaceProvider(
      apiKey: 'hf-test',
      baseUrl: 'https://router.huggingface.test/v1',
      httpClient: MockClient((_) async => http.Response(
            jsonEncode({
              'data': [
                {'id': 'meta-llama/Llama-3.1-8B-Instruct'},
                {'id': 'Qwen/Qwen2.5-7B-Instruct'},
                {'not-an-id': true},
              ],
            }),
            200,
          )),
    );
    final models = await p.listModels();
    expect(models, ['meta-llama/Llama-3.1-8B-Instruct', 'Qwen/Qwen2.5-7B-Instruct']);
  });

  test('listModels fail-closed tanpa token', () async {
    final p = HuggingFaceProvider(
      apiKey: '',
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );
    await expectLater(p.listModels(), throwsStateError);
  });
}
