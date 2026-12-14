// Test speech_stt (docs/71): multipart /audio/transcriptions, fail-closed
// tanpa api key, path di luar workspace ditolak, file tidak ada → error,
// language opsional diteruskan, error HTTP diteruskan jelas.

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

final session = Session(id: 's1', channel: 'test', userKey: 'u1');

http.Response _json(Map<String, dynamic> body, [int status = 200]) =>
    http.Response(jsonEncode(body), status,
        headers: {'content-type': 'application/json'});

void main() {
  late Directory tmp;
  late ToolContext ctx;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('voicestt');
    ctx = ToolContext(session: session, workspacePath: tmp.path);
  });
  tearDown(() async => tmp.delete(recursive: true));

  test('tanpa api key → error fail-closed, tanpa panggilan HTTP', () async {
    var called = false;
    final tool = SpeechSttTool(
      baseUrl: 'https://as.example/v1',
      model: 'whisper-1',
      apiKey: '',
      client: MockClient((_) async {
        called = true;
        return _json({'text': 'x'});
      }),
    );
    final r = await tool.run({'path': 'a.wav'}, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('fail-closed'));
    expect(called, isFalse);
  });

  test('path di luar workspace ditolak', () async {
    final tool = SpeechSttTool(
      baseUrl: 'https://as.example/v1',
      model: 'whisper-1',
      apiKey: 'k',
      client: MockClient((_) async => _json({'text': 'x'})),
    );
    final r = await tool.run({'path': '../../etc/passwd'}, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('di luar workspace'));
  });

  test('file tidak ada → error jelas', () async {
    final tool = SpeechSttTool(
      baseUrl: 'https://as.example/v1',
      model: 'whisper-1',
      apiKey: 'k',
      client: MockClient((_) async => _json({'text': 'x'})),
    );
    final r = await tool.run({'path': 'tidak-ada.wav'}, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('tidak ditemukan'));
  });

  test('sukses: multipart berisi model + file, language opsional',
      () async {
    File('${tmp.path}/rekaman.wav').writeAsBytesSync([1, 2, 3, 4]);
    String? auth;
    String? boundary;
    String body = '';
    final tool = SpeechSttTool(
      baseUrl: 'https://as.example/v1',
      model: 'whisper-1',
      apiKey: 'rahasia',
      client: MockClient((req) async {
        auth = req.headers['authorization'];
        boundary = req.headers['content-type'];
        body = utf8.decode(req.bodyBytes, allowMalformed: true);
        return _json({'text': 'halo dunia'});
      }),
    );
    final r = await tool.run({'path': 'rekaman.wav'}, ctx);
    expect(r.isError, isFalse);
    final decoded = jsonDecode(r.content) as Map<String, dynamic>;
    expect(decoded['text'], 'halo dunia');
    expect(decoded['model'], 'whisper-1');
    expect(decoded['path'], 'rekaman.wav');
    expect(auth, 'Bearer rahasia');
    expect(boundary, contains('multipart/form-data'));
    expect(body, contains('name="model"'));
    expect(body, contains('whisper-1'));
    expect(body, contains('name="file"'));
    expect(body.contains('name="language"'), isFalse);
  });

  test('language diteruskan bila diberikan', () async {
    File('${tmp.path}/a.wav').writeAsBytesSync([1]);
    var body = '';
    final tool = SpeechSttTool(
      baseUrl: 'https://as.example/v1',
      model: 'whisper-1',
      apiKey: 'k',
      client: MockClient((req) async {
        body = utf8.decode(req.bodyBytes, allowMalformed: true);
        return _json({'text': 'x'});
      }),
    );
    final r = await tool.run({'path': 'a.wav', 'language': 'id'}, ctx);
    expect(r.isError, isFalse);
    expect(body, contains('name="language"'));
    expect(body, contains('id'));
  });

  test('HTTP non-200 → error dengan status', () async {
    File('${tmp.path}/a.wav').writeAsBytesSync([1]);
    final tool = SpeechSttTool(
      baseUrl: 'https://as.example/v1',
      model: 'whisper-1',
      apiKey: 'k',
      client: MockClient((_) async => _json(
          {'error': {'message': 'invalid key'}}, 401)),
    );
    final r = await tool.run({'path': 'a.wav'}, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('401'));
  });

  test('file melebihi 25 MiB ditolak sebelum dikirim', () async {
    File('${tmp.path}/besar.wav').writeAsBytesSync(
      List.filled(25 * 1024 * 1024 + 1, 0),
    );
    var called = false;
    final tool = SpeechSttTool(
      baseUrl: 'https://as.example/v1',
      model: 'whisper-1',
      apiKey: 'k',
      client: MockClient((_) async {
        called = true;
        return _json({'text': 'x'});
      }),
    );
    final r = await tool.run({'path': 'besar.wav'}, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('25 MiB'));
    expect(called, isFalse);
  });
}
