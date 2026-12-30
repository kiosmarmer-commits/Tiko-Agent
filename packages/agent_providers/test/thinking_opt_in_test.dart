import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// Extended thinking legacy (`thinking.type: enabled` + budget) sudah
/// deprecated — Claude 4.7+ menolak request yang memuatnya (HTTP 400).
/// Kedua provider native harus TIDAK mengirimnya secara otomatis; hanya
/// bila diaktifkan eksplisit lewat `thinkingEnabled`.
ChatRequest _reqWithEffort() => const ChatRequest(
      messages: [ChatMessage(role: 'user', content: 'halo')],
      reasoningEffort: 'high',
      stream: false,
    );

void main() {
  group('thinking legacy opt-in', () {
    test('Anthropic default: field thinking tidak ikut terkirim', () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({'content': [], 'stop_reason': 'end_turn'}),
          200,
        );
      });
      final provider = AnthropicProvider(
        apiKey: 'test-key',
        httpClient: client,
      );
      await provider.chat(_reqWithEffort()).toList();

      final body = jsonDecode(captured!.body) as Map<String, dynamic>;
      expect(body.containsKey('thinking'), isFalse);
      expect(body['temperature'], isNot(1));
    });

    test('Anthropic thinkingEnabled: field thinking ikut terkirim', () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({'content': [], 'stop_reason': 'end_turn'}),
          200,
        );
      });
      final provider = AnthropicProvider(
        apiKey: 'test-key',
        httpClient: client,
        thinkingEnabled: true,
      );
      await provider.chat(_reqWithEffort()).toList();

      final body = jsonDecode(captured!.body) as Map<String, dynamic>;
      final thinking = body['thinking'] as Map<String, dynamic>?;
      expect(thinking, isNotNull);
      expect(thinking!['type'], 'enabled');
      expect(thinking['budget_tokens'], isA<int>());
    });

    test('Bedrock default: additionalModelRequestFields thinking tidak ada',
        () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response('{}', 200);
      });
      final provider = BedrockProvider(
        id: 'aws',
        region: 'us-west-2',
        model: 'anthropic.claude-sonnet-4-20250514-v1:0',
        accessKeyId: 'AKIA-TEST',
        secretAccessKey: 'secret-test',
        httpClient: client,
      );
      await provider.chat(_reqWithEffort()).toList();

      final body = jsonDecode(captured!.body) as Map<String, dynamic>;
      final extra = body['additionalModelRequestFields']
          as Map<String, dynamic>?;
      expect(extra, isNull);
    });

    test('Bedrock thinkingEnabled: thinking ikut terkirim', () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response('{}', 200);
      });
      final provider = BedrockProvider(
        id: 'aws',
        region: 'us-west-2',
        model: 'anthropic.claude-sonnet-4-20250514-v1:0',
        accessKeyId: 'AKIA-TEST',
        secretAccessKey: 'secret-test',
        httpClient: client,
        thinkingEnabled: true,
      );
      await provider.chat(_reqWithEffort()).toList();

      final body = jsonDecode(captured!.body) as Map<String, dynamic>;
      final extra = body['additionalModelRequestFields']
          as Map<String, dynamic>?;
      expect(extra, isNotNull);
      expect(extra!['thinking']['type'], 'enabled');
    });
  });
}
