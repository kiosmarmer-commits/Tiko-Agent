// docs/89 — test balasan suara per-channel di DiscordGateway:
// attachment audio via Bot API multipart (payload_json + files[0]),
// deteksi pesan suara dari MESSAGE_CREATE (attachment content_type
// audio/*), fallback teks fail-open. Default off — knob
// `voice.reply_voice` (docs/86).
import 'dart:async';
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

const _voiceCreate = {
  'author': {'id': '42', 'username': 'u', 'bot': false},
  'channel_id': '777',
  'id': 'm1',
  'content': '',
  'attachments': [
    {
      'id': 'a1',
      'filename': 'voice-message.ogg',
      'content_type': 'audio/ogg',
    },
  ],
};

const _textCreate = {
  'author': {'id': '42', 'username': 'u', 'bot': false},
  'channel_id': '777',
  'id': 'm2',
  'content': 'pakai teks saja',
};

(MockClient, List<http.BaseRequest>, List<String>) _mockClient() {
  final requests = <http.BaseRequest>[];
  final bodies = <String>[];
  final client = MockClient.streaming((req, bodyStream) async {
    requests.add(req);
    bodies.add(await bodyStream.bytesToString());
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode({'id': 'sent-1'}))),
      200,
    );
  });
  return (client, requests, bodies);
}

DiscordGateway _gw(
  http.Client client, {
  _FakeTts? tts,
  bool replyVoice = false,
  int replyVoiceMaxChars = 1000,
}) {
  return DiscordGateway(
    botToken: 'tok',
    allowedUserIds: const {'42'},
    tts: tts,
    replyVoice: replyVoice,
    replyVoiceMaxChars: replyVoiceMaxChars,
    httpClient: client,
  );
}

Future<void> _waitFor(bool Function() cond, String reason) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!cond()) {
    if (DateTime.now().isAfter(end)) fail('timeout: $reason');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  test('reply_voice off (default) → balasan tetap teks JSON, TTS tidak dipanggil',
      () async {
    final tts = _FakeTts();
    final (client, requests, bodies) = _mockClient();
    final gw = _gw(client, tts: tts);
    final sub = gw.inbound.listen((_) {});
    gw.handleMessageCreate(Map<String, dynamic>.from(_voiceCreate));
    await _waitFor(() => gw.lastMessageWasVoice('777'), 'voice tercatat');

    await gw.send(
      const OutboundMessage(sessionKey: 'discord:777', text: 'jawaban'),
    );
    await sub.cancel();

    expect(tts.calls, 0, reason: 'knob off — TTS tidak boleh dipanggil');
    expect(requests.whereType<http.MultipartRequest>(), isEmpty);
    expect(requests, hasLength(1));
    expect(
      jsonDecode(bodies.single)['content'],
      'jawaban',
      reason: 'balasan tetap terkirim sebagai teks',
    );
  });

  test('reply_voice on + channel terakhirnya suara → multipart files[0] '
      '+ payload_json, tanpa JSON teks', () async {
    final tts = _FakeTts();
    final (client, requests, bodies) = _mockClient();
    final gw = _gw(client, tts: tts, replyVoice: true);
    final sub = gw.inbound.listen((_) {});
    gw.handleMessageCreate(Map<String, dynamic>.from(_voiceCreate));
    await _waitFor(() => gw.lastMessageWasVoice('777'), 'voice tercatat');

    await gw.send(
      const OutboundMessage(sessionKey: 'discord:777', text: 'jawaban'),
    );
    await sub.cancel();

    expect(tts.calls, 1);
    expect(tts.lastText, 'jawaban');
    final audios = requests
        .whereType<http.MultipartRequest>()
        .where((r) => r.url.path.endsWith('/messages'))
        .toList();
    expect(audios, hasLength(1), reason: 'balasan terkirim sebagai audio');
    expect(audios.single.files.single.field, 'files[0]');
    expect(audios.single.files.single.filename, 'reply.mp3');
    final payload =
        jsonDecode(audios.single.fields['payload_json']!) as Map<String, dynamic>;
    expect(payload['content'], 'jawaban');
    expect(
      requests.where((r) => r is! http.MultipartRequest),
      isEmpty,
      reason: 'jalur teks JSON tidak boleh dipakai saat audio sukses',
    );
  });

  test('TTS gagal → fallback teks JSON (balasan tidak pernah hilang)',
      () async {
    final tts = _FakeTts(fail: true);
    final (client, requests, bodies) = _mockClient();
    final gw = _gw(client, tts: tts, replyVoice: true);
    final sub = gw.inbound.listen((_) {});
    gw.handleMessageCreate(Map<String, dynamic>.from(_voiceCreate));
    await _waitFor(() => gw.lastMessageWasVoice('777'), 'voice tercatat');

    await gw.send(
      const OutboundMessage(sessionKey: 'discord:777', text: 'jawaban'),
    );
    await sub.cancel();

    expect(tts.calls, 1);
    expect(requests.whereType<http.MultipartRequest>(), isEmpty);
    expect(
      jsonDecode(bodies.single)['content'],
      'jawaban',
      reason: 'fail-open: balasan teks tetap terkirim',
    );
  });

  test('teks melebihi reply_voice_max_chars → dikirim sebagai teks', () async {
    final tts = _FakeTts();
    final (client, requests, bodies) = _mockClient();
    final gw = _gw(client, tts: tts, replyVoice: true, replyVoiceMaxChars: 10);
    final sub = gw.inbound.listen((_) {});
    gw.handleMessageCreate(Map<String, dynamic>.from(_voiceCreate));
    await _waitFor(() => gw.lastMessageWasVoice('777'), 'voice tercatat');

    await gw.send(
      const OutboundMessage(
        sessionKey: 'discord:777',
        text: 'teks ini jauh lebih panjang dari sepuluh',
      ),
    );
    await sub.cancel();

    expect(tts.calls, 0, reason: 'teks > cap — jalur audio dilewati');
    expect(requests.whereType<http.MultipartRequest>(), isEmpty);
    expect(jsonDecode(bodies.single)['content'], isNotNull);
  });

  test('channel terakhirnya teks (bukan suara) → balasan tetap teks', () async {
    final tts = _FakeTts();
    final (client, requests, bodies) = _mockClient();
    final gw = _gw(client, tts: tts, replyVoice: true);
    final sub = gw.inbound.listen((_) {});
    gw.handleMessageCreate(Map<String, dynamic>.from(_textCreate));
    await _waitFor(() => gw.lastMessageWasVoice('777') == false, 'teks tercatat');

    await gw.send(
      const OutboundMessage(sessionKey: 'discord:777', text: 'jawaban'),
    );
    await sub.cancel();

    expect(tts.calls, 0, reason: 'chat bukan chat suara — audio dilewati');
    expect(requests.whereType<http.MultipartRequest>(), isEmpty);
    expect(jsonDecode(bodies.single)['content'], 'jawaban');
  });
}
