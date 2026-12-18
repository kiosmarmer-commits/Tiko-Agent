import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/src/bedrock_provider.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

class _CapturingClient extends http.BaseClient {
  _CapturingClient(this.response);
  final Map<String, dynamic> response;
  Map<String, dynamic>? lastBody;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = request is http.Request ? request.body : '';
    lastBody = body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(body) as Map<String, dynamic>;
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(response))),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

void main() {
  test('assistant toolCalls: teks sebelum tool call tidak dibuang', () async {
    final client = _CapturingClient({
      'output': {
        'message': {
          'content': [
            {'text': 'ok'},
          ],
        },
      },
      'stopReason': 'end_turn',
      'usage': {'inputTokens': 1, 'outputTokens': 1, 'totalTokens': 2},
    });
    final p = BedrockProvider(
      id: 'bedrock',
      region: 'us-east-1',
      model: 'anthropic.claude-v2:1',
      accessKeyId: 'AKIA-test',
      secretAccessKey: 'secret-test',
      httpClient: client,
    );
    await p
        .chat(
          const ChatRequest(
            messages: [
              ChatMessage(role: 'user', content: 'cuaca di Bandung?'),
              ChatMessage(
                role: 'assistant',
                content: 'Saya cek dulu cuacanya.',
                toolCalls: [
                  ToolCall(
                    id: 't1',
                    name: 'get_weather',
                    args: {'kota': 'Bandung'},
                  ),
                ],
              ),
              ChatMessage(role: 'tool', content: '20C', toolCallId: 't1'),
            ],
          ),
        )
        .toList();

    final messages = client.lastBody?['messages'] as List<dynamic>;
    final assistant = messages[1] as Map<String, dynamic>;
    final content = assistant['content'] as List<dynamic>;
    expect(
      content.first,
      {'text': 'Saya cek dulu cuacanya.'},
      reason:
          'Converse menerima campuran blok text + toolUse — membuang '
          'teks menghilangkan konteks penalaran dari riwayat',
    );
    expect((content.last as Map<String, dynamic>)['toolUse'], isNotNull);
  });
}
