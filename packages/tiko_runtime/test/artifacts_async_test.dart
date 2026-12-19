import 'dart:io';

import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

void main() {
  late Directory temp;
  late TikoRuntime runtime;
  late Directory workspace;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('artifacts-async_');
    workspace = Directory('${temp.path}/workspace');
    await workspace.create();
    final config = File('${temp.path}/config.yaml');
    await config.writeAsString('''
providers:
  mock:
    type: openai_compat
    base_url: http://127.0.0.1:1/v1
    api_key: sk-test
default_provider: mock
data_dir: ${temp.path}/data
memory:
  backend: json
logs_dir: ${temp.path}/logs
workspace: ${workspace.path}
security:
  mode: ask
mcp:
  servers: []
''');
    runtime = await TikoRuntime.create(configPath: config.path);
  });

  tearDown(() async {
    await runtime.close();
    await temp.delete(recursive: true);
  });

  test(
    'artifacts asynchronous menolak file sensitif dan state runtime',
    () async {
      await File('${workspace.path}/.env').writeAsString('SECRET=x');
      await expectLater(
        runtime.artifactsReadAsync('.env'),
        throwsArgumentError,
      );
      await expectLater(
        runtime.artifactsDownloadAsync('.env'),
        throwsArgumentError,
      );
      await expectLater(
        runtime.artifactsPublishAsync('.env'),
        throwsArgumentError,
      );
      await expectLater(
        runtime.artifactsDiffAsync('.env'),
        throwsArgumentError,
      );
      await expectLater(
        runtime.artifactsReadAsync('.tiko/usage_anchor/x.json'),
        throwsArgumentError,
      );
    },
  );

  test(
    'artifacts asynchronous membatasi file besar tanpa read penuh',
    () async {
      final large = File('${workspace.path}/large.txt');
      final oldContent = List.filled(30000, 'x' * 100).join('\n');
      await large.writeAsString(oldContent);
      final result = await runtime.artifactsReadAsync(
        'large.txt',
        maxBytes: 1000,
      );
      expect(result['truncated'], isTrue);
      expect((result['content'] as String).length, 1000);

      await large.copy('${workspace.path}/large.txt.bak');
      await large.writeAsString(List.filled(30000, 'y' * 100).join('\n'));
      final diff = await runtime.artifactsDiffAsync(
        'large.txt',
        maxEntries: 10,
      );
      expect(diff['bounded'], isTrue);
      expect(diff['truncated'], isTrue);
      expect((diff['lines'] as List).length, lessThanOrEqualTo(10));
    },
  );
}
