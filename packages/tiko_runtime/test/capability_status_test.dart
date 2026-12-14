import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// P0.3 (Fase F): status kapabilitas untuk GUI — level jujur per grup.
/// Default tanpa provider nyata = mock → status `degraded` + flag
/// `default_provider_mock` untuk wizard onboarding.
void main() {
  late Directory temp;
  late TikoRuntime runtime;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko_cap_status_');
    final config = File('${temp.path}/agent.yaml');
    await config.writeAsString('''
providers:
  chat:
    mock:
      type: mock
      scenario: single_tool
routine:
  enabled: true
''');
    runtime = await TikoRuntime.create(configPath: config.path);
  });

  tearDown(() async {
    await runtime.events.close();
    await temp.delete(recursive: true);
  });

  test('CAP-STATUS-1: default mock → degraded + flag mock + grup lengkap',
      () {
    final status = runtime.capabilityStatus();
    expect(status['ok'], isTrue);
    expect(status['degraded'], isTrue);
    expect(status['default_provider'], 'mock');
    expect(status['default_provider_mock'], isTrue);
    final groups = status['groups'] as List;
    final ids = groups.map((g) => g['id']).toSet();
    expect(
        ids,
        containsAll([
          'chat_provider',
          'memory_embed',
          'memory_external',
          'mcp',
          'plugins',
          'routine',
          'tools',
          'browser',
          'scheduler',
        ]));
    final chat = groups.firstWhere((g) => g['id'] == 'chat_provider');
    expect(chat['status'], 'degraded');
    expect(chat['detail'], contains('mock'));
    final routine = groups.firstWhere((g) => g['id'] == 'routine');
    expect(routine['status'], 'configured');
  });

  test('CAP-STATUS-2: provider nyata terkonfigurasi → bukan degraded',
      () async {
    final config = File('${temp.path}/agent-real.yaml');
    await config.writeAsString('''
providers:
  default_chat: local
  chat:
    local:
      type: ollama_native
      base_url: http://127.0.0.1:11434
''');
    final real = await TikoRuntime.create(configPath: config.path);
    try {
      final status = real.capabilityStatus();
      expect(status['degraded'], isFalse);
      expect(status['default_provider_mock'], isFalse);
      final chat =
          (status['groups'] as List).firstWhere((g) => g['id'] == 'chat_provider');
      expect(chat['status'], 'configured');
    } finally {
      await real.events.close();
    }
  });
}
