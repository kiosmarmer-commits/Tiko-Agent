// docs/86 — test balasan suara per-channel (voice reply) di TelegramGateway:
// chat yang pesan terakhirnya suara/audio mendapat balasan audio via
// provider TTS (sendAudio); gagal jatuh balik ke teks (fail-open). Default
// off — knob eksplisit di setiap test.
import 'dart:async';
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_gateway/agent_gateway.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// Provider TTS palsu: mencatat panggilan, dapat dibuat gagal.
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

const _voiceUpdate = {
  'update_id': 500,
  'message': {
    'message_id': 7,
    'from': {'id': 42, 'username': 'u'},
    'chat': {'id': 77, 'type': 'private'},
    'voice': {'file_id': 'f1', 'duration': 2},
  },
};

const _textUpdate = {
  'update_id': 501,
  'message': {
    'message_id': 8,
    'from': {'id': 42, 'username': 'u'},
    'chat': {'id': 88, 'type': 'private'},
    'text': 'pakai teks saja',
  },
};

/// Client mock: getUpdates selalu mengembalikan [updates]; method lain
/// dicatat (JSON body utk sendMessage, multipart utk sendAudio).
(MockClient, List<http.BaseRequest>) _mockClient({
  List<Map<String, dynamic>> updates = const [],
}) {
  final queue = List<Map<String, dynamic>>.from(updates);
  final requests = <http.BaseRequest>[];
  final client = MockClient.streaming((req, bodyStream) async {
    requests.add(req);
    await bodyStream.bytesToString();
    // Throttle (docs/86): tanpa jeda, rantai respons mock instan membentuk
    // loop microtask murni yang membintre timer event loop (Future.delayed
    // di test tidak pernah menyala) dan menumbuhkan memori tanpa batas
    // (ter-observasi: runner CI OOM-kill saat test agent_gateway). Jeda 10ms
    // meniru latensi long-poll Telegram dan memutus rantai tersebut.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    if (req.url.path.endsWith('/getUpdates')) {
      final one = queue.isEmpty ? null : queue.removeAt(0);
      return http.StreamedResponse(
        Stream.value(utf8.encode(
          jsonEncode({'ok': true, 'result': one == null ? [] : [one]}),
        )),
        200,
      );
    }
    return http.StreamedResponse(
      Stream.value(
          utf8.encode(jsonEncode({'ok': true, 'result': {'message_id': 1}}))),
      200,
    );
  });
  return (client, requests);
}

Future<void> _waitFor(bool Function() cond, String reason) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!cond()) {
    if (DateTime.now().isAfter(end)) fail('timeout: $reason');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  test('reply_voice off (default) → balasan tetap teks, TTS tidak dipanggil',
      () async {
    final tts = _FakeTts();
    final (client, requests) = _mockClient(updates: [_voiceUpdate]);
    final gw = TelegramGateway(
      token: 't',
      allowedUserIds: {42},
      httpClient: client,
      tts: tts,
      // replyVoice tidak diset = false (default).
    );
    final sub = gw.inbound.listen((_) {});
    await gw.start();
    await _waitFor(
      () => requests.any((r) => r.url.path.endsWith('/getUpdates')),
      'poll dimulai',
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await gw.stop();

    await gw.send(const OutboundMessage(sessionKey: 'tg:77', text: 'jawaban'));
    await gw.close();
    await sub.cancel();

    expect(tts.calls, 0, reason: 'knob off — TTS tidak boleh dipanggil');
    expect(requests.where((r) => r.url.path.endsWith('/sendAudio')), isEmpty);
    expect(
      requests.where((r) => r.url.path.endsWith('/sendMessage')),
      hasLength(1),
      reason: 'balasan tetap terkirim sebagai teks',
    );
  });

  test('reply_voice on + chat terakhirnya suara → sendAudio multipart, '
      'caption berisi teks, tanpa sendMessage', () async {
    final tts = _FakeTts();
    final (client, requests) = _mockClient(updates: [_voiceUpdate]);
    final gw = TelegramGateway(
      token: 't',
      allowedUserIds: {42},
      httpClient: client,
      tts: tts,
      replyVoice: true,
    );
    final sub = gw.inbound.listen((_) {});
    await gw.start();
    await _waitFor(
      () => requests.any((r) => r.url.path.endsWith('/getUpdates')),
      'poll dimulai',
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await gw.stop();

    await gw.send(const OutboundMessage(sessionKey: 'tg:77', text: 'jawaban'));
    await gw.close();
    await sub.cancel();

    expect(tts.calls, 1);
    expect(tts.lastText, 'jawaban');
    final audios = requests
        .whereType<http.MultipartRequest>()
        .where((r) => r.url.path.endsWith('/sendAudio'))
        .toList();
    expect(audios, hasLength(1), reason: 'balasan terkirim sebagai audio');
    expect(audios.single.fields['chat_id'], '77');
    expect(audios.single.fields['caption'], 'jawaban');
    expect(audios.single.files.map((f) => f.field), contains('audio'));
    expect(
      requests.where((r) => r.url.path.endsWith('/sendMessage')),
      isEmpty,
      reason: 'jalur teks tidak boleh dipakai saat audio sukses',
    );
  });

  test('TTS gagal → fallback sendMessage (balasan tidak pernah hilang)',
      () async {
    final tts = _FakeTts(fail: true);
    final (client, requests) = _mockClient(updates: [_voiceUpdate]);
    final gw = TelegramGateway(
      token: 't',
      allowedUserIds: {42},
      httpClient: client,
      tts: tts,
      replyVoice: true,
    );
    final sub = gw.inbound.listen((_) {});
    await gw.start();
    await _waitFor(
      () => requests.any((r) => r.url.path.endsWith('/getUpdates')),
      'poll dimulai',
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await gw.stop();

    await gw.send(const OutboundMessage(sessionKey: 'tg:77', text: 'jawaban'));
    await gw.close();
    await sub.cancel();

    expect(tts.calls, 1);
    expect(
      requests.where((r) => r.url.path.endsWith('/sendAudio')),
      isEmpty,
      reason: 'sendAudio gagal tidak boleh dibiarkan — jatuh balik ke teks',
    );
    expect(
      requests.where((r) => r.url.path.endsWith('/sendMessage')),
      hasLength(1),
      reason: 'fail-open: balasan teks tetap terkirim',
    );
  });

  test('teks melebihi reply_voice_max_chars → dikirim sebagai teks', () async {
    final tts = _FakeTts();
    final (client, requests) = _mockClient(updates: [_voiceUpdate]);
    final gw = TelegramGateway(
      token: 't',
      allowedUserIds: {42},
      httpClient: client,
      tts: tts,
      replyVoice: true,
      replyVoiceMaxChars: 10,
    );
    final sub = gw.inbound.listen((_) {});
    await gw.start();
    await _waitFor(
      () => requests.any((r) => r.url.path.endsWith('/getUpdates')),
      'poll dimulai',
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await gw.stop();

    await gw.send(
      const OutboundMessage(sessionKey: 'tg:77', text: 'teks ini jauh lebih panjang dari sepuluh'),
    );
    await gw.close();
    await sub.cancel();

    expect(tts.calls, 0, reason: 'teks > cap — jalur audio dilewati');
    expect(
      requests.where((r) => r.url.path.endsWith('/sendMessage')),
      hasLength(1),
    );
  });

  test('chat terakhirnya teks (bukan suara) → balasan tetap teks', () async {
    final tts = _FakeTts();
    final (client, requests) = _mockClient(updates: [_textUpdate]);
    final gw = TelegramGateway(
      token: 't',
      allowedUserIds: {42},
      httpClient: client,
      tts: tts,
      replyVoice: true,
    );
    final sub = gw.inbound.listen((_) {});
    await gw.start();
    await _waitFor(
      () => requests.any((r) => r.url.path.endsWith('/getUpdates')),
      'poll dimulai',
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await gw.stop();

    await gw.send(const OutboundMessage(sessionKey: 'tg:88', text: 'jawaban'));
    await gw.close();
    await sub.cancel();

    expect(tts.calls, 0, reason: 'chat bukan chat suara — audio dilewati');
    expect(
      requests.where((r) => r.url.path.endsWith('/sendMessage')),
      hasLength(1),
    );
  });

  test('pesan teks setelah suara menghapus status suara chat', () async {
    final tts = _FakeTts();
    final (client, requests) = _mockClient(updates: [
      _voiceUpdate,
      {
        'update_id': 502,
        'message': {
          'message_id': 9,
          'from': {'id': 42, 'username': 'u'},
          'chat': {'id': 77, 'type': 'private'},
          'text': 'sekarang teks biasa',
        },
      },
    ]);
    final gw = TelegramGateway(
      token: 't',
      allowedUserIds: {42},
      httpClient: client,
      tts: tts,
      replyVoice: true,
    );
    final sub = gw.inbound.listen((_) {});
    await gw.start();
    await _waitFor(
      () => requests.where((r) => r.url.path.endsWith('/getUpdates')).length >= 2,
      'dua batch update diproses',
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await gw.stop();

    await gw.send(const OutboundMessage(sessionKey: 'tg:77', text: 'jawaban'));
    await gw.close();
    await sub.cancel();

    expect(tts.calls, 0, reason: 'chat sudah berganti ke teks — audio dilewati');
    expect(
      requests.where((r) => r.url.path.endsWith('/sendMessage')),
      hasLength(1),
    );
  });
}
