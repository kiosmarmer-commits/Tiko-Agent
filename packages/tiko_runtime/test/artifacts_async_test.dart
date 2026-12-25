import 'dart:io';

import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

void main() {
  Directory? temp;
  late Directory workspace;
  TikoRuntime? runtime;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('artifacts-async_');
    final tempDir = temp!;
    workspace = Directory('${tempDir.path}/workspace');
    await workspace.create();
    final config = File('${tempDir.path}/config.yaml');
    await config.writeAsString('''
providers:
  mock:
    type: openai_compat
    base_url: http://127.0.0.1:1/v1
    api_key: sk-test
default_provider: mock
data_dir: ${tempDir.path}/data
memory:
  backend: json
logs_dir: ${tempDir.path}/logs
workspace: ${workspace.path}
security:
  mode: ask
mcp:
  servers: []
''');
    // Artifact path-safety tests do not exercise SQLite. Force the documented
    // JSON memory fallback so CI does not contend for native SQLite startup
    // while the workspace test suites execute concurrently.
    runtime = await TikoRuntime.create(
      configPath: config.path,
      env: {
        ...Platform.environment,
        'TIKO_FORCE_JSON_MEMORY': '1',
      },
    );
  });

  tearDown(() async {
    final activeRuntime = runtime;
    runtime = null;
    if (activeRuntime != null) await activeRuntime.close();

    final tempDir = temp;
    temp = null;
    if (tempDir != null && await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'artifacts asynchronous menolak file sensitif dan state runtime',
    () async {
      final activeRuntime = runtime!;
      await File('${workspace.path}/.env').writeAsString('SECRET=x');
      await expectLater(
        activeRuntime.artifactsReadAsync('.env'),
        throwsArgumentError,
      );
      await expectLater(
        activeRuntime.artifactsDownloadAsync('.env'),
        throwsArgumentError,
      );
      await expectLater(
        activeRuntime.artifactsPublishAsync('.env'),
        throwsArgumentError,
      );
      await expectLater(
        activeRuntime.artifactsDiffAsync('.env'),
        throwsArgumentError,
      );
      await expectLater(
        activeRuntime.artifactsReadAsync('.tiko/usage_anchor/x.json'),
        throwsArgumentError,
      );
    },
  );

  test(
    'artifacts asynchronous membatasi file besar tanpa read penuh',
    () async {
      final activeRuntime = runtime!;
      final large = File('${workspace.path}/large.txt');
      final oldContent = List.filled(30000, 'x' * 100).join('\n');
      await large.writeAsString(oldContent);
      final result = await activeRuntime.artifactsReadAsync(
        'large.txt',
        maxBytes: 1000,
      );
      expect(result['truncated'], isTrue);
      expect((result['content'] as String).length, 1000);

      await large.copy('${workspace.path}/large.txt.bak');
      await large.writeAsString(List.filled(30000, 'y' * 100).join('\n'));
      final diff = await activeRuntime.artifactsDiffAsync(
        'large.txt',
        maxEntries: 10,
      );
      expect(diff['bounded'], isTrue);
      expect(diff['truncated'], isTrue);
      expect((diff['lines'] as List).length, lessThanOrEqualTo(10));
    },
  );
}
