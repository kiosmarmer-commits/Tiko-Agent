// docs/80 — verifikasi e2e jalur vision runtime (A.4): lampiran gambar
// dari `rt.chat` ditempel ke pesan user terakhir sebagai content part
// `image_url` (data URL base64) di request OpenAI-compat. Fail-closed:
// gambar > 4 MiB, mime non-image, dan byte non-Uint8List dilewati; maks 4
// gambar per turn.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

class _FakeOpenAI {
  _FakeOpenAI._(this._server);
  final HttpServer _server;
  final List<Map<String, dynamic>> requests = [];

  static Future<_FakeOpenAI> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final api = _FakeOpenAI._(server);
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      api.requests.add(jsonDecode(body) as Map<String, dynamic>);
      req.response.headers.contentType =
          ContentType.parse('text/event-stream');
      req.response.write(
        'data: {"choices": [{"delta": {"content": "ok"}, '
        '"finish_reason": null}]}\n\n'
        'data: {"choices": [{"delta": {}, "finish_reason": "stop"}], '
        '"usage": {"prompt_tokens": 1, "completion_tokens": 1, '
        '"total_tokens": 2}}\n\n'
        'data: [DONE]\n\n',
      );
      await req.response.close();
    }, onError: (Object _) {});
    return api;
  }

  String get baseUrl => 'http://127.0.0.1:${_server.port}/v1';

  Future<void> close() => _server.close(force: true);
}

Future<String> _prepare(Directory temp, String baseUrl) async {
  final configDir = await Directory(p.join(temp.path, 'config')).create();
  final config = File(p.join(configDir.path, 'agent.yaml'));
  await config.writeAsString('''
profile: default
workspace: ${temp.path}
storage:
  data_dir: ${p.join(temp.path, 'data')}
providers:
  default_chat: fake
  chat:
    fake:
      type: openai_compat
      base_url: "$baseUrl"
      model: fake-1
agent:
  max_iterations: 4
''');
  return config.path;
}

Attachment image(List<int> bytes, {String mime = 'image/png'}) => Attachment(
      type: 'image',
      urlOrBytes: Uint8List.fromList(bytes),
      mime: mime,
      name: 'snap.png',
    );

List<dynamic> contentOfLastUser(Map<String, dynamic> body) {
  final messages = body['messages'] as List<dynamic>;
  final lastUser = messages.reversed
      .firstWhere((m) => (m as Map<String, dynamic>)['role'] == 'user')
      as Map<String, dynamic>;
  return lastUser['content'] as List<dynamic>;
}

void main() {
  late Directory temp;
  late _FakeOpenAI fake;
  late String configPath;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko_vision_e2e_');
    fake = await _FakeOpenAI.start();
    configPath = await _prepare(temp, fake.baseUrl);
  });

  tearDown(() async {
    await fake.close();
    await temp.delete(recursive: true);
  });

  test('lampiran gambar → content part image_url (data URL) di request', () async {
    final rt = await TikoRuntime.create(configPath: configPath);
    addTearDown(rt.close);

    await rt.chat('gambar ini apa?', attachments: [image([1, 2, 3, 4])]);

    expect(fake.requests, hasLength(1));
    final content = contentOfLastUser(fake.requests.single);
    expect(content, hasLength(2));
    expect(content[0], isA<Map>().having(
      (m) => m['type'],
      'type',
      'text',
    ));
    expect(content[1], isA<Map>().having(
      (m) => m['type'],
      'type',
      'image_url',
    ));
    final url = (content[1] as Map)['image_url']['url'] as String;
    expect(url, startsWith('data:image/png;base64,'));
    expect(
      base64Decode(url.substring('data:image/png;base64,'.length)),
      [1, 2, 3, 4],
    );
  });

  test('maks 4 gambar per turn; sisanya dilewati (fail-closed)', () async {
    final rt = await TikoRuntime.create(configPath: configPath);
    addTearDown(rt.close);

    await rt.chat('banyak gambar', attachments: [
      image([1]),
      image([2]),
      image([3]),
      image([4]),
      image([5]),
    ]);

    final content = contentOfLastUser(fake.requests.single);
    expect(
      content.where((part) => (part as Map)['type'] == 'image_url'),
      hasLength(4),
    );
  });

  test('gambar > 4 MiB dan mime non-image dilewati tanpa gagal turn',
      () async {
    final rt = await TikoRuntime.create(configPath: configPath);
    addTearDown(rt.close);

    final answer = await rt.chat('campuran', attachments: [
      image(List.filled(4 * 1024 * 1024 + 1, 65)),
      image([9], mime: 'application/octet-stream'),
      image([7], mime: 'image/jpeg'),
    ]);
    expect(answer, 'ok');

    final content = contentOfLastUser(fake.requests.single);
    final imageParts =
        content.where((part) => (part as Map)['type'] == 'image_url');
    expect(imageParts, hasLength(1));
    expect(
      ((imageParts.single as Map)['image_url'] as Map)['url'],
      startsWith('data:image/jpeg;base64,'),
    );
  });

  test('turn teks tanpa gambar tetap content string murni', () async {
    final rt = await TikoRuntime.create(configPath: configPath);
    addTearDown(rt.close);

    await rt.chat('halo');
    final messages = fake.requests.single['messages'] as List<dynamic>;
    final lastUser = messages.reversed
        .firstWhere((m) => (m as Map<String, dynamic>)['role'] == 'user')
        as Map<String, dynamic>;
    expect(lastUser['content'], isA<String>());
  });
}
