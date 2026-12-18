import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  const req = ChatRequest(
    messages: [ChatMessage(role: 'user', content: 'hai')],
    stream: true,
  );

  group('OpenRouterProvider', () {
    test('stream teks: LlmDone selalu di-emit di akhir', () async {
      final sse =
          'data: {"choices": [{"delta": {"content": "halo"}}]}\n\n'
          'data: {"choices": [{"delta": {"content": " dunia"}}]}\n\n'
          'data: [DONE]\n\n';
      final provider = OpenRouterProvider(
        apiKey: 'k',
        httpClient: MockClient.streaming(
          (req, body) async =>
              http.StreamedResponse(Stream.value(utf8.encode(sse)), 200),
        ),
      );
      final out = await provider.chat(req).toList();
      expect(
        out.whereType<LlmDone>(),
        hasLength(1),
        reason: 'konsumen stream butuh penanda akhir respons',
      );
      final text = out.whereType<LlmTextDelta>().map((e) => e.delta).join();
      expect(text, 'halo dunia');
    });

    test('tool call terfragmen antar chunk dirangkai utuh', () async {
      final sse =
          'data: {"choices": [{"delta": {"tool_calls": [{"index": 0, '
          '"id": "call_1", "function": {"name": "calc", "arguments": ""}}]}}]}\n\n'
          'data: {"choices": [{"delta": {"tool_calls": [{"index": 0, '
          '"function": {"arguments": "{\\"expr"}}]}}]}\n\n'
          'data: {"choices": [{"delta": {"tool_calls": [{"index": 0, '
          '"function": {"arguments": "ession\\": \\"2+3\\"}"}}]}}]}\n\n'
          'data: [DONE]\n\n';
      final provider = OpenRouterProvider(
        apiKey: 'k',
        httpClient: MockClient.streaming(
          (req, body) async =>
              http.StreamedResponse(Stream.value(utf8.encode(sse)), 200),
        ),
      );
      final out = await provider.chat(req).toList();
      final calls = out.whereType<LlmToolCall>().toList();
      expect(
        calls,
        hasLength(1),
        reason: 'fragmen arguments tidak boleh di-emit per chunk',
      );
      expect(calls.first.call.id, 'call_1');
      expect(calls.first.call.name, 'calc');
      expect(calls.first.call.args, {'expression': '2+3'});
      expect(out.whereType<LlmError>(), isEmpty);
      expect(out.whereType<LlmDone>(), hasLength(1));
    });

    test('dua tool call paralel dipisah per index', () async {
      final sse =
          'data: {"choices": [{"delta": {"tool_calls": ['
          '{"index": 0, "id": "a", "function": {"name": "calc", '
          '"arguments": "{\\"expression\\": \\"1+1\\"}"}}, '
          '{"index": 1, "id": "b", "function": {"name": "datetime", '
          '"arguments": "{}"}}]}}]}\n\n'
          'data: [DONE]\n\n';
      final provider = OpenRouterProvider(
        apiKey: 'k',
        httpClient: MockClient.streaming(
          (req, body) async =>
              http.StreamedResponse(Stream.value(utf8.encode(sse)), 200),
        ),
      );
      final out = await provider.chat(req).toList();
      final calls = out.whereType<LlmToolCall>().toList();
      expect(calls, hasLength(2));
      expect(calls[0].call.name, 'calc');
      expect(calls[0].call.args, {'expression': '1+1'});
      expect(calls[1].call.name, 'datetime');
    });
  });
}
