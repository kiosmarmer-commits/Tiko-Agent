import 'dart:io';

import 'package:test/test.dart';

import 'package:tiko_runtime/tiko_runtime.dart';

/// Guard aksi pull model dari GUI: hanya Ollama loopback yang diizinkan,
/// nama model divalidasi, provider unknown ditolak. Discovery katalog semua
/// provider juga diverifikasi di sini.
void main() {
  late Directory temp;
  late TikoRuntime rt;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko-pull-guard-');
    await Directory('${temp.path}/skills').create(recursive: true);
    await File('${temp.path}/agent.yaml').writeAsString('''
profile: default
workspace: "."
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
    ollama_local:
      type: openai_compat
      base_url: "http://127.0.0.1:11434/v1"
      model: qwen2.5:3b
    ollama_remote:
      type: openai_compat
      base_url: "https://example.com/v1"
      model: remote-1
      api_key: env:TIKO_TEST_DUMMY_KEY
''');
    rt = await TikoRuntime.create(configPath: '${temp.path}/agent.yaml');
  });

  tearDown(() async {
    await rt.close();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('canPullModel hanya true untuk Ollama loopback', () {
    expect(rt.canPullModel('ollama_local'), isTrue);
    expect(rt.canPullModel('ollama_remote'), isFalse);
    expect(rt.canPullModel('mock'), isFalse);
  });

  test('configuredModelOf mengembalikan model terkonfigurasi', () {
    expect(rt.configuredModelOf('ollama_local'), 'qwen2.5:3b');
    expect(rt.configuredModelOf('mock'), isNull);
  });

  test('pull model untuk provider unknown ditolak StateError', () async {
    expect(
      () => rt.pullProviderModel('tidak_ada', 'qwen2.5:3b'),
      throwsStateError,
    );
  });

  test('pull model dengan nama invalid ditolak ArgumentError', () async {
    expect(
      () => rt.pullProviderModel('ollama_local', 'bad model;rm -rf /'),
      throwsArgumentError,
    );
  });

  test('pull model untuk provider non-Ollama ditolak StateError', () async {
    expect(
      () => rt.pullProviderModel('mock', 'm1'),
      throwsStateError,
    );
  });

  test('pull model untuk Ollama non-loopback ditolak StateError', () async {
    expect(
      () => rt.pullProviderModel('ollama_remote', 'remote-1'),
      throwsStateError,
    );
  });

  test('discoverAllProviderModels mengembalikan katalog per provider', () async {
    // Hilangkan provider remote agar discovery tetap loopback/deterministik.
    await File('${temp.path}/agent.yaml').writeAsString('''
profile: default
workspace: "."
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
    ollama_local:
      type: openai_compat
      base_url: "http://127.0.0.1:11434/v1"
      model: qwen2.5:3b
''');
    await rt.reloadProviderConfig();
    final catalog = await rt.discoverAllProviderModels();
    final providers = catalog['providers'] as Map;
    expect(providers.containsKey('ollama_local'), isTrue);
    expect(providers.containsKey('mock'), isTrue);
    expect(providers['ollama_local']['can_pull'], isTrue);
    expect(providers['ollama_local']['configured_model'], 'qwen2.5:3b');
    expect(providers['mock']['models'], isEmpty);
  });
}
