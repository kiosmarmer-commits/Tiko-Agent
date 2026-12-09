import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_gateway/agent_gateway.dart';
import 'package:path/path.dart' as p;
import 'package:tiko_runtime/src/tts_speak_tool.dart';
import 'package:test/test.dart';

class _FakeTts implements TtsProvider {
  _FakeTts();
  String? lastVoice;
  String? lastModel;
  String? lastText;

  @override
  String get id => 'openai-tts';

  @override
  Future<List<int>> synthesize(
    String text, {
    String? voice,
    String? model,
  }) async {
    lastText = text;
    lastVoice = voice;
    lastModel = model;
    return utf8.encode('AUDIO:$text');
  }
}

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tts_speak_');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  ToolContext _ctx() => ToolContext(
        session: Session(id: 's1', channel: 'cli', userKey: 'u'),
        workspacePath: temp.path,
      );

  test('TTS-1: sintesis → file mp3 di workspace/voice + JSON path', () async {
    final tts = _FakeTts();
    final tool = TtsSpeakTool(tts);
    final r = await tool.run({
      'text': 'halo dunia',
      'voice': 'alloy',
      'model': 'tts-1',
      'filename': 'salam',
    }, _ctx());
    expect(r.isError, isFalse);
    final json = jsonDecode(r.content) as Map<String, dynamic>;
    final f = File(json['path'] as String);
    expect(await f.exists(), isTrue);
    expect(await f.readAsString(), 'AUDIO:halo dunia');
    expect(json['bytes'], 16);
    expect(tts.lastVoice, 'alloy');
    expect(tts.lastModel, 'tts-1');
  });

  test('TTS-2: filename di-sanitize anti traversal', () async {
    final tool = TtsSpeakTool(_FakeTts());
    final r = await tool.run({
      'text': 'x',
      'filename': '../../etc/passwd',
    }, _ctx());
    expect(r.isError, isFalse);
    final json = jsonDecode(r.content) as Map<String, dynamic>;
    final path = json['path'] as String;
    expect(path.startsWith(p.join(temp.path, 'voice')), isTrue);
    expect(path.contains('..'), isFalse);
  });

  test('TTS-3: nama duplikat di-suffix, teks kosong ditolak', () async {
    final tool = TtsSpeakTool(_FakeTts());
    final r1 = await tool.run({'text': 'a', 'filename': 'same'}, _ctx());
    final r2 = await tool.run({'text': 'b', 'filename': 'same'}, _ctx());
    expect(r1.isError, isFalse);
    expect(r2.isError, isFalse);
    final p1 = jsonDecode(r1.content)['path'] as String;
    final p2 = jsonDecode(r2.content)['path'] as String;
    expect(p1, isNot(p2));

    final empty = await tool.run({'text': '  '}, _ctx());
    expect(empty.isError, isTrue);
  });


  test('TTS-4: teks melebihi batas ditolak fail-closed', () async {
    final tool = TtsSpeakTool(_FakeTts());
    final r = await tool.run({'text': 'x' * 5000}, _ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('terlalu panjang'));
  });
}
