import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

/// Client palsu yang merekam body request dan membalas completion non-stream
/// yang valid — untuk memverifikasi field hint OpenAI tidak bocor ke
/// backend strict saat `openAiHints` non-aktif.
class _CaptureClient extends http.BaseClient {
  _CaptureClient(this.bodies);
  final List<Map<String, dynamic>> bodies;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final req = request as http.Request;
    bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode({
        'choices': [
          {'message': {'role': 'assistant', 'content': 'halo'}},
        ],
      }))),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

ChatRequest _req() => const ChatRequest(
      messages: [
        ChatMessage(role: 'system', content: 'Anda asisten.'),
        ChatMessage(role: 'user', content: 'halo'),
      ],
      serviceTier: 'default',
      reasoningEffort: 'high',
      stream: false,
    );

void main() {
  group('OpenAiCompatProvider openAiHints', () {
    test('default: field hint OpenAI tidak ikut terkirim', () async {
      final bodies = <Map<String, dynamic>>[];
      final p = OpenAiCompatProvider(
        id: 'gemini',
        baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
        model: 'gemini-2.0-flash',
        httpClient: _CaptureClient(bodies),
        promptCache: PromptCacheManager(),
      );
      await p.chat(_req()).drain<void>();

      expect(bodies, hasLength(1));
      final body = bodies.first;
      expect(body.containsKey('prompt_cache_key'), isFalse);
      expect(body.containsKey('service_tier'), isFalse);
      expect(body.containsKey('reasoning_effort'), isFalse);
    });

    test('openAiHints aktif: field hint ikut terkirim', () async {
      final bodies = <Map<String, dynamic>>[];
      final p = OpenAiCompatProvider(
        id: 'openai',
        baseUrl: 'https://api.openai.com/v1',
        model: 'gpt-4o',
        httpClient: _CaptureClient(bodies),
        promptCache: PromptCacheManager(),
        openAiHints: true,
      );
      await p.chat(_req()).drain<void>();

      expect(bodies, hasLength(1));
      final body = bodies.first;
      expect(body.containsKey('prompt_cache_key'), isTrue);
      expect(body['service_tier'], 'default');
      expect(body['reasoning_effort'], 'high');
    });
  });
}
