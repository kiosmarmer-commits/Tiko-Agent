import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_gateway/agent_gateway.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

class _FakeStt extends SttClient {
  _FakeStt(this.result) : super();

  final String result;
  String? path;
  bool fileExisted = false;

  @override
  Future<String?> transcribeFile(String path) async {
    this.path = path;
    fileExisted = File(path).existsSync();
    return result;
  }
}

void main() {
  test('WhatsApp voice webhook diunduh lalu ditranskripsi', () async {
    final stt = _FakeStt('halo dari WhatsApp');
    final client = MockClient((request) async {
      if (request.url.host == 'graph.facebook.com') {
        return http.Response(
          jsonEncode({
            'url': 'https://lookaside.fbsbx.com/audio',
            'mime_type': 'audio/ogg',
          }),
          200,
        );
      }
      expect(request.url.host, 'lookaside.fbsbx.com');
      return http.Response.bytes([1, 2, 3], 200);
    });
    final gateway = WhatsAppGateway(
      phoneNumberId: 'phone',
      accessToken: 'token',
      verifyToken: 'verify',
      client: client,
      stt: stt,
    );
    final payload = {
      'entry': [
        {
          'changes': [
            {
              'value': {
                'messages': [
                  {
                    'from': '62812',
                    'id': 'm1',
                    'timestamp': '1',
                    'type': 'voice',
                    'voice': {'id': 'media-1'},
                  },
                ],
              },
            },
          ],
        },
      ],
    };

    final messages = await gateway.parseWebhookWithStt(jsonEncode(payload));
    expect(messages, hasLength(1));
    expect(messages.single['text'], 'halo dari WhatsApp');
    expect(messages.single['from'], '62812');
    expect(stt.fileExisted, isTrue);
    expect(stt.path, isNotNull);
  });

  test('Discord audio attachment menjadi inbound teks setelah STT', () async {
    final stt = _FakeStt('halo dari Discord');
    final client = MockClient((request) async {
      expect(request.url.host, 'cdn.discordapp.com');
      return http.Response.bytes([1, 2, 3], 200);
    });
    final gateway = DiscordGateway(
      botToken: 'bot-token',
      allowedUserIds: const {'42'},
      httpClient: client,
      stt: stt,
    );
    final messages = <InboundMessage>[];
    final subscription = gateway.inbound.listen(messages.add);
    await gateway.handleMessageCreate({
      'author': {'id': '42', 'username': 'u', 'bot': false},
      'channel_id': '777',
      'id': 'm2',
      'content': '',
      'attachments': [
        {
          'id': 'a1',
          'filename': 'voice.ogg',
          'content_type': 'audio/ogg',
          'url': 'https://cdn.discordapp.com/attachments/1/2/voice.ogg',
        },
      ],
    });
    await Future<void>.delayed(Duration.zero);
    await subscription.cancel();

    expect(messages, hasLength(1));
    expect(messages.single.text, 'halo dari Discord');
    expect(messages.single.sessionKey, 'discord:777');
    expect(stt.fileExisted, isTrue);
  });
}
