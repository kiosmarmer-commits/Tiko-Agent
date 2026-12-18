import 'dart:convert';

import 'package:agent_providers/agent_providers.dart';
import 'package:http/http.dart' as http;
import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  group('provider presets (Hermes-parity catalog)', () {
    test('preset utama tersedia', () {
      expect(findProviderPreset('openrouter'), isNotNull);
      expect(findProviderPreset('deepseek'), isNotNull);
      expect(findProviderPreset('groq'), isNotNull);
      expect(findProviderPreset('kimi-cn'), isNotNull); // dash -> underscore
      expect(findProviderPreset('OpenRouter'), isNotNull); // case-insensitive
      expect(findProviderPreset('ollama_cloud'), isNotNull);
      expect(findProviderPreset('openai_codex'), isNotNull);
      expect(findProviderPreset('openai_codex')!.transport, 'responses');
      expect(findProviderPreset('azure')!.transport, 'azure');
      expect(findProviderPreset('bedrock')!.transport, 'bedrock');
      expect(findProviderPreset('anthropic')!.transport, 'anthropic_messages');
    });

    test('preset tidak dikenal -> null', () {
      expect(findProviderPreset('nonexistent'), isNull);
      expect(findProviderPreset(''), isNull);
    });

    test('preset lokal OpenAI-compat tersedia (docs/97)', () {
      const expected = <String, String>{
        'jan': 'http://127.0.0.1:1337/v1',
        'gpt4all': 'http://127.0.0.1:4891/v1',
        'localai': 'http://127.0.0.1:8080/v1',
        'sglang': 'http://127.0.0.1:30000/v1',
        'mlx_lm': 'http://127.0.0.1:8080/v1',
      };
      expected.forEach((id, baseUrl) {
        final preset = findProviderPreset(id);
        expect(preset, isNotNull, reason: 'preset $id harus ada');
        expect(preset!.baseUrl, baseUrl);
        expect(preset.transport, 'chat_completions');
        expect(
          preset.defaultModel,
          isNull,
          reason: 'preset lokal tanpa model default — model diisi user',
        );
      });
      // alias dash-underscore sama seperti preset lain
      expect(findProviderPreset('mlx-lm')!.id, 'mlx_lm');
    });

    test('preset router open source self-hosted tersedia', () {
      const expected = <String, String>{
        '9router': 'http://127.0.0.1:20128/v1',
        'bifrost': 'http://127.0.0.1:8080/v1',
        'portkey_gateway': 'http://127.0.0.1:8787/v1',
        'agentgateway': 'http://127.0.0.1:3000/v1',
        'new_api': 'http://127.0.0.1:3000/v1',
      };
      expected.forEach((id, baseUrl) {
        final preset = findProviderPreset(id);
        expect(preset, isNotNull, reason: 'preset $id harus ada');
        expect(preset!.baseUrl, baseUrl);
        expect(preset.transport, 'chat_completions');
        expect(
          preset.defaultModel,
          isNull,
          reason: 'preset router tanpa model default — model diisi user',
        );
      });
      // alias dash-underscore: type: new-api tetap resolve ke new_api
      expect(findProviderPreset('new-api')!.id, 'new_api');
      expect(findProviderPreset('portkey-gateway')!.id, 'portkey_gateway');
    });

    test('catalog mencakup 30+ preset', () {
      expect(providerPresets.length, greaterThanOrEqualTo(35));
    });
  });

  group('CredentialPool', () {
    test('rotasi round-robin pada kegagalan', () {
      final pool = CredentialPool(['k1', 'k2', 'k3']);
      expect(pool.current, 'k1');
      expect(pool.reportFailure(), 'k2');
      expect(pool.reportFailure(), 'k3');
      expect(pool.reportFailure(), 'k1');
      expect(pool.rotations, 3);
    });

    test('key kosong ditolak', () {
      expect(() => CredentialPool(['', '  ']), throwsArgumentError);
      expect(() => CredentialPool(const []), throwsArgumentError);
    });

    test('OpenAiCompatProvider rotasi saat 401 lalu sukses', () async {
      var requests = 0;
      final provider = OpenAiCompatProvider(
        id: 'p',
        baseUrl: 'http://localhost:1/v1',
        model: 'm',
        credentialPool: CredentialPool(['bad', 'good']),
        httpClient: _FakeClient((req) async {
          requests++;
          final auth = req.headers['Authorization'];
          if (auth == 'Bearer bad') {
            return http.Response('{"error":"unauthorized"}', 401);
          }
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': 'ok'},
                  'finish_reason': 'stop',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final events = await provider
          .chat(
            const ChatRequest(
              messages: [ChatMessage(role: 'user', content: 'halo')],
              stream: false,
            ),
          )
          .toList();

      expect(requests, 2);
      expect(events.whereType<LlmTextDelta>().isNotEmpty, isTrue);
      expect(events.whereType<LlmError>(), isEmpty);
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
