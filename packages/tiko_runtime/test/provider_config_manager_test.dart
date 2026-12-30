import 'dart:convert';
import 'dart:io';

import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

/// Provider config manager (GUI-P0): CRUD `providers.chat` atomik via
/// ConfigStore + env file 0600 untuk secret, tanpa secret di config YAML.
void main() {
  late Directory tempDir;
  late String configPath;
  late ProviderConfigManager manager;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('provider-config-test');
    configPath = '${tempDir.path}/config/agent.yaml';
    await Directory('${tempDir.path}/config').create(recursive: true);
    final dataDir = '${tempDir.path}/data';
    await Directory(dataDir).create(recursive: true);
    await File(configPath).writeAsString('''
profile: default
workspace: ${tempDir.path}/ws
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
      enabled: true
security:
  mode: ask
''');
    manager = ProviderConfigManager(
      configPath: configPath,
      dataDir: dataDir,
    );
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  test('upsert menulis entry config + secret ke env file (bukan YAML)',
      () async {
    final result = await manager.upsert({
      'id': 'openai-main',
      'type': 'openai',
      'api_key': 'sk-rahasia-123',
      'model': 'gpt-4o',
    });
    expect(result['ok'], isTrue);
    expect(result['secret_env_var'], 'TIKO_PROVIDER_OPENAI-MAIN_API_KEY');
    expect(result['restart_required'], isTrue);

    final yaml = File(configPath).readAsStringSync();
    expect(yaml.contains('sk-rahasia-123'), isFalse,
        reason: 'secret tidak boleh masuk config');
    expect(yaml.contains('env:TIKO_PROVIDER_OPENAI-MAIN_API_KEY'), isTrue);

    final envFile = File(
        '${tempDir.path}/data/${OnboardingWizard.envFileName}');
    expect(envFile.existsSync(), isTrue);
    final envMap = OnboardingWizard.parseEnvFile(envFile.readAsStringSync());
    expect(envMap['TIKO_PROVIDER_OPENAI-MAIN_API_KEY'], 'sk-rahasia-123');

    // Config hasil commit tetap valid penuh.
    final (_, issues) = TikoConfig.load(configPath);
    expect(issues.where((i) => i.fatal), isEmpty, reason: '$issues');
  });

  test('snapshot memuat entry + status secret', () async {
    await manager.upsert({
      'id': 'openai-main',
      'type': 'openai',
      'api_key': 'sk-rahasia-123',
    });
    final snap = manager.snapshot(env: {
      'TIKO_PROVIDER_OPENAI-MAIN_API_KEY': 'sk-rahasia-123',
    });
    final entry = snap['providers']
        .firstWhere((p) => p['id'] == 'openai-main') as Map<String, dynamic>;
    expect(entry['type'], 'openai');
    expect(entry['secret_present'], isTrue);
    expect(entry['secret_env_var'], 'TIKO_PROVIDER_OPENAI-MAIN_API_KEY');
    expect(entry['enabled'], isTrue);
    expect((snap['presets'] as List).isNotEmpty, isTrue);
    expect(snap['default'], 'mock');
  });

  test('upsert mempertahankan entry lain (merge, bukan replace)', () async {
    await manager.upsert({'id': 'ollama-local', 'type': 'ollama_native'});
    await manager.upsert({
      'id': 'deepseek-utama',
      'type': 'deepseek',
      'api_key': 'sk-ds',
    });
    final snap = manager.snapshot();
    final ids = [
      for (final p in snap['providers'] as List) p['id'],
    ];
    expect(ids, containsAll(['mock', 'ollama-local', 'deepseek-utama']));
  });

  test('upsert validasi: id/tipe/base_url', () async {
    expect(
      () => manager.upsert({'id': 'Bad ID!', 'type': 'mock'}),
      throwsArgumentError,
    );
    expect(
      () => manager.upsert({'id': 'x-1', 'type': 'tidak-ada'}),
      throwsArgumentError,
    );
    expect(
      () => manager.upsert({
        'id': 'x-1',
        'type': 'openai_compat',
        'base_url': 'bukan-url',
      }),
      throwsArgumentError,
    );
    expect(
      () => manager.upsert({
        'id': 'x-1',
        'type': 'openai_compat',
        'api_key_ref': 'sk-raw-bukan-env',
      }),
      throwsArgumentError,
    );
  });

  test('remove menolak default dan id tak dikenal', () async {
    await expectLater(manager.remove('mock'), throwsStateError);
    await expectLater(manager.remove('tidak-ada'), throwsStateError);
    await manager.upsert({'id': 'extra', 'type': 'mock'});
    final result = await manager.remove('extra');
    expect(result['ok'], isTrue);
    final snap = manager.snapshot();
    final ids = [for (final p in snap['providers'] as List) p['id']];
    expect(ids, isNot(contains('extra')));
  });

  test('testConnection probe endpoint lokal (ok + auth gagal)', () async {
    final server = await HttpServer.bind('127.0.0.1', 0);
    late String? seenAuth;
    server.listen((req) async {
      seenAuth = req.headers.value('authorization');
      if (req.headers.value('authorization') == 'Bearer sk-benar') {
        req.response.statusCode = 200;
        req.response.write(jsonEncode({
          'data': [
            {'id': 'm1'},
            {'id': 'm2'},
          ],
        }));
      } else {
        req.response.statusCode = 401;
      }
      await req.response.close();
    });

    final ok = await manager.testConnection({
      'type': 'openai_compat',
      'base_url': 'http://127.0.0.1:${server.port}/v1',
      'api_key': 'sk-benar',
    });
    expect(ok['ok'], isTrue);
    expect(ok['models'], 2);
    expect(seenAuth, 'Bearer sk-benar');

    final bad = await manager.testConnection({
      'type': 'openai_compat',
      'base_url': 'http://127.0.0.1:${server.port}/v1',
      'api_key': 'sk-salah',
    });
    expect(bad['ok'], isFalse);
    expect(bad['status'], 401);

    final skipped = await manager.testConnection({'type': 'mock'});
    expect(skipped['skipped'], isTrue);

    await server.close(force: true);
  });

  test('upsert openai_compat base_url lokal tanpa API key diterima', () async {
    final result = await manager.upsert({
      'id': 'ollama_local',
      'type': 'openai_compat',
      'base_url': 'http://127.0.0.1:11434/v1',
      'model': 'qwen2.5:3b',
    });
    expect(result['ok'], isTrue);
    final (_, issues) = TikoConfig.load(configPath);
    expect(issues.where((i) => i.fatal), isEmpty, reason: '$issues');
  });

  test('upsert openai_compat base_url publik tanpa API key ditolak', () async {
    await expectLater(
      manager.upsert({
        'id': 'openai-custom',
        'type': 'openai_compat',
        'base_url': 'https://api.openai.com/v1',
      }),
      throwsArgumentError,
    );
  });

  test('setDefault mengubah default_chat dan config tetap valid', () async {
    await manager.upsert({
      'id': 'ollama_local',
      'type': 'openai_compat',
      'base_url': 'http://127.0.0.1:11434/v1',
    });
    final result = await manager.setDefault('ollama_local');
    expect(result['ok'], isTrue);
    expect(manager.snapshot()['default'], 'ollama_local');
    final (_, issues) = TikoConfig.load(configPath);
    expect(issues.where((i) => i.fatal), isEmpty, reason: '$issues');
  });

  test('setDefault menolak provider tidak ada atau disabled', () async {
    await expectLater(manager.setDefault('tidak-ada'), throwsStateError);
    await manager.upsert({
      'id': 'ollama_local',
      'type': 'openai_compat',
      'base_url': 'http://127.0.0.1:11434/v1',
      'enabled': false,
    });
    await expectLater(
      manager.setDefault('ollama_local'),
      throwsStateError,
    );
  });

  test('rollback mengembalikan config ke revisi sebelumnya', () async {
    await manager.upsert({
      'id': 'ollama_local',
      'type': 'openai_compat',
      'base_url': 'http://127.0.0.1:11434/v1',
    });
    expect(manager.snapshot()['default'], 'mock');
    await manager.setDefault('ollama_local');
    expect(manager.snapshot()['default'], 'ollama_local');

    final history = await manager.history();
    expect(history.length, greaterThanOrEqualTo(2));

    final result = await manager.rollback(1);
    expect(result['ok'], isTrue);
    expect(result['rolled_back_to'], 1);
    expect(manager.snapshot()['default'], 'mock');
    final (_, issues) = TikoConfig.load(configPath);
    expect(issues.where((i) => i.fatal), isEmpty, reason: '$issues');
  });

  test('rollback menolak revision tidak ditemukan atau tidak valid', () async {
    await expectLater(manager.rollback(99), throwsStateError);
    await expectLater(manager.rollback(0), throwsArgumentError);
  });
}
