// docs/80 — wiring asset host di TikoRuntime: config `agent.assets` on →
// saveAsset/readAsset roundtrip; off → gagal jujur / null (fail-closed).
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

Future<String> _prepare(Directory temp, {required bool assetsOn}) async {
  final configDir = await Directory(p.join(temp.path, 'config')).create();
  final config = File(p.join(configDir.path, 'agent.yaml'));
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
agent:
  max_iterations: 4
  assets: ${assetsOn ? 'true' : 'false'}
  assets_public_base_url: "https://tiko.example.com"
''');
  return config.path;
}

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko_assets_runtime_');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  test('assets on: saveAsset → readAsset roundtrip via runtime', () async {
    final rt = await TikoRuntime.create(
      configPath: await _prepare(temp, assetsOn: true),
    );
    addTearDown(rt.close);

    final saved = await rt.saveAsset([4, 5, 6], 'image/png',
        filename: 'snap.png');
    expect(saved['url'],
        startsWith('https://tiko.example.com/v1/assets/'));
    final id = saved['id'] as String;
    expect(id, hasLength(64));

    final read = rt.readAsset(id);
    expect(read, isNotNull);
    expect(read!['mime'], 'image/png');
    expect(read['bytes'], isA<List<int>>());
  });

  test('assets off: saveAsset gagal jujur, readAsset null (fail-closed)',
      () async {
    final rt = await TikoRuntime.create(
      configPath: await _prepare(temp, assetsOn: false),
    );
    addTearDown(rt.close);

    await expectLater(
      rt.saveAsset([1], 'image/png'),
      throwsA(isA<StateError>()),
    );
    final id =
        'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    expect(rt.readAsset(id), isNull);
  });
}
