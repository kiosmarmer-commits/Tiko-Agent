import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// Hot-reload provider config (GUI-P3): rebuild provider + router dari
/// config file terbaru tanpa restart; gagal config invalid = fail-closed.
void main() {
  late Directory temp;
  late TikoRuntime rt;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko-hot-reload-');
    await Directory('${temp.path}/skills').create(recursive: true);
    await File('${temp.path}/agent.yaml').writeAsString('''
profile: default
workspace: "."
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
''');
    rt = await TikoRuntime.create(configPath: '${temp.path}/agent.yaml');
  });

  tearDown(() async {
    await rt.close();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  void writeConfig(String body) =>
      File('${temp.path}/agent.yaml').writeAsStringSync(body);

  test('reload: provider baru + default baru berlaku tanpa restart', () async {
    expect(rt.providerIds(), ['mock']);
    expect(rt.config.defaultProvider, 'mock');

    writeConfig('''
profile: default
workspace: "."
providers:
  default_chat: backup
  chat:
    mock:
      type: mock
    backup:
      type: mock
''');

    final result = await rt.reloadProviderConfig();

    expect(result['ok'], isTrue);
    expect(result['restart_required'], isFalse);
    expect(result['default'], 'backup');
    expect(rt.providerIds(), containsAll(['mock', 'backup']));
    expect(rt.config.defaultProvider, 'backup');
    expect(rt.providerById('backup'), isNotNull);
    expect(rt.config.providers['backup'], isNotNull);
  });

  test('reload: config invalid -> StateError, state lama utuh', () async {
    writeConfig('''
profile: default
workspace: "."
providers:
  default_chat: ghost
  chat:
    mock:
      type: mock
''');

    await expectLater(rt.reloadProviderConfig(), throwsStateError);

    expect(rt.config.defaultProvider, 'mock');
    expect(rt.providerIds(), ['mock']);
    expect(rt.providerById('mock'), isNotNull);
  });

  test('reload: provider dihapus -> hilang dari router', () async {
    expect(rt.providerIds(), ['mock']);

    writeConfig('''
profile: default
workspace: "."
providers:
  default_chat: backup
  chat:
    backup:
      type: mock
''');

    final result = await rt.reloadProviderConfig();

    expect(result['ok'], isTrue);
    expect(rt.providerIds(), ['backup']);
    expect(rt.providerById('mock'), isNull);
  });
}
