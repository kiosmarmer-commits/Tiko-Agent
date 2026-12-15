// docs/89 — test balasan suara per-channel di WhatsAppGateway:
// upload media Cloud API + pesan audio, tracking LRU voice via
// parseWebhook, dan kegagalan melempar (fail-open ada di adapter reply
// host agentd). Default off — knob `voice.reply_voice` (docs/86).
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_gateway/agent_gateway.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

class _FakeTts implements TtsProvider {
  _FakeTts({this.fail = false});

  final bool fail;
  int calls = 0;
  String lastText = '';

  @override
  String get id => 'fake-tts';

  @override
  Future<List<int>> synthesize(
    String text, {
    String? voice,
    String? model,
  }) async {
    calls++;
    lastText = text;
    if (fail) throw StateError('tts down');
    return utf8.encode('MP3FAKE:$text');
  }
}

void main() {
  test('sendAudio: upload media multipart lalu kirim pesan audio (id media)',
      () async {
    final requests = <http.BaseRequest>[];
    final bodies = <String>[];
    final client = MockClient.streaming((req, bodyStream) async {
      requests.add(req);
      final body = await bodyStream.bytesToString();
      bodies.add(body);
      if (req.url.path.endsWith('/media')) {
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({'id': 'MEDIA123'}))),
          200,
        );
      }
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode({
          'messaging_product': 'whatsapp',
          'messages': [
            {'id': 'wamid.X'},
          ],
        }))),
        200,
      );
    });
    final gw = WhatsAppGateway(
      phoneNumberId: 'PNID',
      accessToken: 'tok',
      verifyToken: 'v',
      client: client,
    );
    final mediaId = await gw.sendAudio('62812', utf8.encode('MP3DATA'));
    expect(mediaId, 'MEDIA123');
    expect(requests, hasLength(2));
    final upload = requests.first;
    expect(upload.url.path.endsWith('/PNID/media'), isTrue);
    expect(upload.method, 'POST');
    expect(
      (upload as http.MultipartRequest).fields['messaging_product'],
      'whatsapp',
    );
    expect(upload.files.single.field, 'file');
    final send = requests.last;
    expect(send.url.path.endsWith('/PNID/messages'), isTrue);
    final sent = jsonDecode(bodies.last) as Map<String, dynamic>;
    expect(sent['type'], 'audio');
    expect((sent['audio'] as Map)['id'], 'MEDIA123');
  });

  test('sendAudio: upload gagal (HTTP 500) → melempar (fail-open di adapter)',
      () async {
    final client = MockClient.streaming((req, bodyStream) async {
      await bodyStream.bytesToString();
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode({'error': 'meledak'}))),
        500,
      );
    });
    final gw = WhatsAppGateway(
      phoneNumberId: 'PNID',
      accessToken: 'tok',
      verifyToken: 'v',
      client: client,
    );
    await expectLater(
      gw.sendAudio('62812', utf8.encode('MP3DATA')),
      throwsA(isA<StateError>()),
    );
  });

  test('parseWebhook: pesan voice → lastMessageWasVoice true', () {
    final gw = WhatsAppGateway(
      phoneNumberId: 'PNID',
      accessToken: 'tok',
      verifyToken: 'v',
    );
    gw.parseWebhook(jsonEncode({
      'entry': [
        {
          'changes': [
            {
              'value': {
                'messages': [
                  {
                    'from': '62812',
                    'id': 'wamid.1',
                    'timestamp': '1',
                    'type': 'voice',
                    'voice': {'id': 'm1'},
                  },
                ],
              },
            },
          ],
        },
      ],
    }));
    expect(gw.lastMessageWasVoice('62812'), isTrue);
    expect(gw.parseWebhook('{"broken"'), isEmpty,
        reason: 'payload korup tetap aman (fail-open)');
  });

  test('parseWebhook: pesan teks setelah voice menghapus status suara', () {
    final gw = WhatsAppGateway(
      phoneNumberId: 'PNID',
      accessToken: 'tok',
      verifyToken: 'v',
    );
    gw.parseWebhook(jsonEncode({
      'entry': [
        {
          'changes': [
            {
              'value': {
                'messages': [
                  {
                    'from': '62812',
                    'id': 'wamid.1',
                    'timestamp': '1',
                    'type': 'audio',
                    'audio': {'id': 'm1'},
                  },
                ],
              },
            },
          ],
        },
      ],
    }));
    expect(gw.lastMessageWasVoice('62812'), isTrue);
    gw.parseWebhook(jsonEncode({
      'entry': [
        {
          'changes': [
            {
              'value': {
                'messages': [
                  {
                    'from': '62812',
                    'id': 'wamid.2',
                    'timestamp': '2',
                    'type': 'text',
                    'text': {'body': 'teks biasa'},
                  },
                ],
              },
            },
          ],
        },
      ],
    }));
    expect(gw.lastMessageWasVoice('62812'), isFalse);
    final texts = gw.parseWebhook(jsonEncode({
      'entry': [
        {
          'changes': [
            {
              'value': {
                'messages': [
                  {
                    'from': '62813',
                    'id': 'wamid.3',
                    'timestamp': '3',
                    'type': 'text',
                    'text': {'body': 'halo'},
                  },
                ],
              },
            },
          ],
        },
      ],
    }));
    expect(texts, hasLength(1));
    expect(texts.single['from'], '62813');
  });

  test('rememberVoiceChat LRU cap 512 (tergeser dari depan)', () {
    final gw = WhatsAppGateway(
      phoneNumberId: 'PNID',
      accessToken: 'tok',
      verifyToken: 'v',
    );
    for (var i = 0; i < 520; i++) {
      gw.rememberVoiceChat('user$i', true);
    }
    expect(gw.lastMessageWasVoice('user0'), isFalse,
        reason: 'entri ter tua ter-evict (cap 512)');
    expect(gw.lastMessageWasVoice('user519'), isTrue);
  });
}
