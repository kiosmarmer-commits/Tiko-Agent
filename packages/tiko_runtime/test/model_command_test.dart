import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

class _FakeOpenAI {
  _FakeOpenAI._(this._server);
  final HttpServer _server;

  String? lastChatModel;
  String? lastAnthropicModel;
  int modelsRequests = 0;
  bool failModels = false;

  static Future<_FakeOpenAI> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final api = _FakeOpenAI._(server);
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      if (req.uri.path == '/v1/models') {
        api.modelsRequests++;
        if (api.failModels) {
          req.response.headers.contentType = ContentType.json;
          req.response.statusCode = 500;
          req.response.write(
              jsonEncode({'error': {'code': 'boom', 'message': 'rusak'}}));
          await req.response.close();
          return;
        }
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'data': [
            {'id': 'fake-1'},
            {'id': 'fake-2'},
            {'id': 'fake-large'},
          ],
        }));
        await req.response.close();
        return;
      }
      if (req.uri.path == '/v1/messages') {
        final payload = jsonDecode(body) as Map<String, dynamic>;
        api.lastAnthropicModel = payload['model'] as String?;
        if (payload['stream'] == true) {
          req.response.headers.contentType =
              ContentType.parse('text/event-stream');
          req.response.write(
            'data: {"type": "message_start", "message": {"usage": '
            '{"input_tokens": 1}}}\n\n'
            'data: {"type": "content_block_delta", "index": 0, "delta": '
            '{"type": "text_delta", "text": "dari anthropic palsu"}}\n\n'
            'data: {"type": "message_delta", "delta": '
            '{"stop_reason": "end_turn"}, "usage": '
            '{"output_tokens": 1}}\n\n'
            'data: {"type": "message_stop"}\n\n',
          );
        } else {
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({
            'content': [
              {'type': 'text', 'text': 'dari anthropic palsu'},
            ],
            'usage': {'input_tokens': 1, 'output_tokens': 1},
            'stop_reason': 'end_turn',
          }));
        }
        await req.response.close();
        return;
      }
      if (req.uri.path == '/api/tags') {
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'models': [
            {'name': 'qwen2.5:3b'},
            {'name': 'llama3.2:1b'},
          ],
        }));
        await req.response.close();
        return;
      }
      if (body.isNotEmpty) {
        final payload = jsonDecode(body) as Map<String, dynamic>;
        api.lastChatModel = payload['model'] as String?;
      }
      req.response.headers.contentType =
          ContentType.parse('text/event-stream');
      req.response.write(
        'data: {"choices": [{"delta": {"content": "dari provider palsu"}, '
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
  final root = baseUrl.replaceAll(RegExp(r'/v1$'), '');
  await config.writeAsString('''
profile: default
workspace: ${temp.path}
storage:
  data_dir: ${p.join(temp.path, 'data')}
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
    fake:
      type: openai_compat
      base_url: "$baseUrl"
      model: fake-1
    ollama-local:
      type: ollama_native
      base_url: "$baseUrl"
      model: qwen2.5:3b
    anthropic-cloud:
      type: anthropic
      base_url: "$root"
      model: claude-fake
      api_key: env:TIKO_TEST_KEY
agent:
  max_iterations: 4
''');
  return config.path;
}

void main() {
  late Directory temp;
  late _FakeOpenAI fake;
  late String configPath;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko_model_cmd_');
    fake = await _FakeOpenAI.start();
    configPath = await _prepare(temp, fake.baseUrl);
  });

  tearDown(() async {
    await fake.close();
    await temp.delete(recursive: true);
  });

  test('/model list menampilkan provider dan sesi aktif', () async {
    final rt = await TikoRuntime.create(configPath: configPath, env: {'TIKO_TEST_KEY': 'k'});
    addTearDown(rt.close);
    final out = await rt.chat('/model');
    expect(out, contains('mock'));
    expect(out, contains('fake'));
    expect(out, contains('sesi ini: mock'));
  });

  test('/model <id> mengalihkan routing sesi; /model default mengembalikan',
      () async {
    final rt = await TikoRuntime.create(configPath: configPath, env: {'TIKO_TEST_KEY': 'k'});
    addTearDown(rt.close);

    final before = await rt.chat('halo');
    expect(before, isNot(contains('dari provider palsu')));

    final switched = await rt.chat('/model fake');
    expect(switched, contains('fake'));

    final after = await rt.chat('halo lagi');
    expect(after, contains('dari provider palsu'));

    final reset = await rt.chat('/model default');
    expect(reset, isNotEmpty);
    final back = await rt.chat('halo lagi dua');
    expect(back, isNot(contains('dari provider palsu')));
  });

  test('/model <id> tidak dikenal ditolak dengan daftar', () async {
    final rt = await TikoRuntime.create(configPath: configPath, env: {'TIKO_TEST_KEY': 'k'});
    addTearDown(rt.close);
    final out = await rt.chat('/model tidak-ada');
    expect(out, contains('tidak dikenal'));
    expect(out, contains('mock'));
  });

  test('/tools menampilkan registry tool + risiko', () async {
    final rt = await TikoRuntime.create(configPath: configPath, env: {'TIKO_TEST_KEY': 'k'});
    addTearDown(rt.close);
    final out = await rt.chat('/tools');
    expect(out, contains('tool terdaftar'));
    expect(out, contains('risk='));
  });

  test('discoverProviderModels: live /models + cache 15 menit', () async {
    final rt = await TikoRuntime.create(configPath: configPath, env: {'TIKO_TEST_KEY': 'k'});
    addTearDown(rt.close);

    final first = await rt.discoverProviderModels('fake');
    expect(first['provider'], 'fake');
    expect(first['discovered'], isTrue);
    expect(first['count'], 3);
    expect(first['models'], containsAll(['fake-1', 'fake-2', 'fake-large']));
    expect(fake.modelsRequests, 1);

    final cached = await rt.discoverProviderModels('fake');
    expect(cached['models'], contains('fake-large'));
    expect(fake.modelsRequests, 1, reason: 'cache 15 menit: satu request saja');
  });

  test('discoverProviderModels: provider tidak dikenal → StateError, '
      'mock → discovered false', () async {
    final rt = await TikoRuntime.create(configPath: configPath, env: {'TIKO_TEST_KEY': 'k'});
    addTearDown(rt.close);

    expect(
      () => rt.discoverProviderModels('tidak-ada'),
      throwsStateError,
    );

    final mock = await rt.discoverProviderModels('mock');
    expect(mock['discovered'], isFalse);
    expect(mock['models'], isEmpty);
  });

  test('discoverProviderModels: ollama_native via /api/tags', () async {
    final rt = await TikoRuntime.create(configPath: configPath, env: {'TIKO_TEST_KEY': 'k'});
    addTearDown(rt.close);

    final out = await rt.discoverProviderModels('ollama-local');
    expect(out['discovered'], isTrue);
    expect(out['configured_model'], 'qwen2.5:3b');
    expect(out['models'], containsAll(['qwen2.5:3b', 'llama3.2:1b']));

    expect(rt.setSessionModel('cli:default', 'ollama-local', 'llama3.2:1b'),
        isTrue);
    expect(rt.sessionModelChoice('cli:default'), 'llama3.2:1b');
  });

  test('setSessionModel memasang provider + model; chat memakai model itu',
      () async {
    final rt = await TikoRuntime.create(configPath: configPath, env: {'TIKO_TEST_KEY': 'k'});
    addTearDown(rt.close);

    expect(rt.setSessionModel('cli:default', 'fake', 'fake-large'), isTrue);
    expect(rt.sessionModelChoice('cli:default'), 'fake-large');
    expect(rt.effectiveSessionProvider('cli:default'), 'fake');

    final out = await rt.chat('halo');
    expect(out, contains('dari provider palsu'));
    expect(fake.lastChatModel, 'fake-large');

    expect(rt.setSessionModel('cli:default', 'fake', null), isTrue);
    expect(rt.sessionModelChoice('cli:default'), isNull);

    expect(rt.setSessionModel('cli:default', 'tidak-ada', 'x'), isFalse);

    rt.clearSessionProvider('cli:default');
    expect(rt.sessionModelChoice('cli:default'), isNull);
  });

  test('override provider tanpa pilihan model memakai model config',
      () async {
    final rt = await TikoRuntime.create(configPath: configPath, env: {'TIKO_TEST_KEY': 'k'});
    addTearDown(rt.close);
    expect(rt.setSessionModel('cli:default', 'fake', null), isTrue);
    await rt.chat('halo');
    expect(fake.lastChatModel, 'fake-1');
  });

  test('discoverProviderModels: gagal tidak di-cache negatif \u2014 retry sukses',
      () async {
    final rt = await TikoRuntime.create(configPath: configPath, env: {'TIKO_TEST_KEY': 'k'});
    addTearDown(rt.close);

    fake.failModels = true;
    final failed = await rt.discoverProviderModels('fake');
    expect(failed['models'], isEmpty);
    expect(failed['count'], 0);
    expect(fake.modelsRequests, 1);

    fake.failModels = false;
    final recovered = await rt.discoverProviderModels('fake');
    expect(recovered['discovered'], isTrue);
    expect(recovered['count'], 3);
    expect(fake.modelsRequests, 2,
        reason: 'kegagalan discovery tidak boleh masuk cache 15 menit');
  });

  test('pin sesi persisten lintas restart runtime', () async {
    final rt = await TikoRuntime.create(configPath: configPath, env: {'TIKO_TEST_KEY': 'k'});
    expect(rt.setSessionModel('cli:default', 'fake', 'fake-large'), isTrue);
    expect(rt.sessionModelChoice('cli:default'), 'fake-large');
    rt.close();

    final rt2 = await TikoRuntime.create(configPath: configPath, env: {'TIKO_TEST_KEY': 'k'});
    addTearDown(rt2.close);
    expect(rt2.effectiveSessionProvider('cli:default'), 'fake');
    expect(rt2.sessionModelChoice('cli:default'), 'fake-large');

    rt2.clearSessionProvider('cli:default');
    expect(rt2.sessionModelChoice('cli:default'), isNull);
  });

  test('discoverProviderModels: anthropic native via /v1/models', () async {
    final rt = await TikoRuntime.create(configPath: configPath, env: {'TIKO_TEST_KEY': 'k'});
    addTearDown(rt.close);

    final out = await rt.discoverProviderModels('anthropic-cloud');
    expect(out['discovered'], isTrue);
    expect(out['configured_model'], 'claude-fake');
    expect(out['count'], 3);
    expect(out['models'], containsAll(['fake-1', 'fake-large']));
  });

  test('pinning model anthropic: pilihan user diterapkan via withModel',
      () async {
    final rt = await TikoRuntime.create(configPath: configPath, env: {'TIKO_TEST_KEY': 'k'});
    addTearDown(rt.close);

    expect(
      rt.setSessionModel('cli:default', 'anthropic-cloud', 'fake-large'),
      isTrue,
    );
    await rt.chat('halo');
    expect(fake.lastAnthropicModel, 'fake-large');
  });
}
