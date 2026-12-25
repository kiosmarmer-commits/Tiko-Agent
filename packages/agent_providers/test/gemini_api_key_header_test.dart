import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

const _apiKey = 'AIza-test/with?query&equals=+percent%25';

void _expectKeyIsOnlyInHeader(http.BaseRequest request) {
  expect(request.headers['x-goog-api-key'], _apiKey);
  expect(request.url.queryParameters.containsKey('key'), isFalse);
  expect(request.url.toString(), isNot(contains(_apiKey)));
}

Map<String, dynamic> _generateResponse() => {
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': 'ok'},
            ],
          },
        },
      ],
    };

void main() {
  group('Gemini API key transport', () {
    test('generateContent non-stream memakai header, bukan query', () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode(_generateResponse()), 200);
      });
      final provider = GeminiProvider(apiKey: _apiKey, httpClient: client);

      await provider
          .chat(const ChatRequest(
            messages: [ChatMessage(role: 'user', content: 'hai')],
            stream: false,
          ))
          .toList();

      expect(captured, isNotNull);
      _expectKeyIsOnlyInHeader(captured!);
      expect(captured!.url.path, contains(':generateContent'));
      expect(captured!.url.query, isEmpty);
    });

    test('streamGenerateContent memakai header dan mempertahankan alt=sse',
        () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        final payload = 'data: ${jsonEncode(_generateResponse())}\n\n';
        return http.Response(
          payload,
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      });
      final provider = GeminiProvider(apiKey: _apiKey, httpClient: client);

      await provider
          .chat(const ChatRequest(
            messages: [ChatMessage(role: 'user', content: 'hai')],
            stream: true,
          ))
          .toList();

      expect(captured, isNotNull);
      _expectKeyIsOnlyInHeader(captured!);
      expect(captured!.url.path, contains(':streamGenerateContent'));
      expect(captured!.url.queryParameters, {'alt': 'sse'});
    });

    test('embedContent memakai header tanpa query key', () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({'embedding': {'values': [0.1, 0.2]}}),
          200,
        );
      });
      final provider = GeminiProvider(apiKey: _apiKey, httpClient: client);

      expect(await provider.embed('halo'), [0.1, 0.2]);
      expect(captured, isNotNull);
      _expectKeyIsOnlyInHeader(captured!);
      expect(captured!.url.path, contains(':embedContent'));
      expect(captured!.url.query, isEmpty);
    });

    test('model discovery memakai header dan mempertahankan pageSize',
        () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'models': [
              {
                'name': 'models/gemini-2.5-flash',
                'supportedGenerationMethods': ['generateContent'],
              },
            ],
          }),
          200,
        );
      });
      final provider = GeminiProvider(apiKey: _apiKey, httpClient: client);

      expect(await provider.discoverModels(), ['gemini-2.5-flash']);
      expect(captured, isNotNull);
      _expectKeyIsOnlyInHeader(captured!);
      expect(captured!.url.path, '/v1beta/models');
      expect(captured!.url.queryParameters, {'pageSize': '1000'});
    });
  });
}
