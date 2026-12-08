import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// G2 (docs/38) — bundling Nous Portal: SecretRef `nous_portal.api_key`
/// mengaktifkan backend pencarian `nous_portal` pada WebSearchTool dan
/// mendaftarkan NousPortalBrowserTool dengan kredensial eksplisit.
void main() {
  late Directory temp;
  late TikoRuntime runtime;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko-portal-wiring-');
    final config = File('${temp.path}/agent.yaml');
    await config.writeAsString('''
workspace: .
storage:
  data_dir: .tiko-data
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
nous_portal:
  enabled: true
  api_key: "env:NOUS_PORTAL_API_KEY"
''');
    runtime = await TikoRuntime.create(
      configPath: config.path,
      allowInvalidConfig: true,
      env: const {'NOUS_PORTAL_API_KEY': 'test-portal-key-123'},
    );
  });

  tearDown(() async {
    await runtime.approvals.close();
    await runtime.events.close();
    await temp.delete(recursive: true);
  });

  test('browser cloud portal terdaftar dengan kredensial SecretRef', () {
    final tool = runtime.registry.get('nous_portal_browser');
    expect(tool, isA<NousPortalBrowserTool>());
    expect((tool! as NousPortalBrowserTool).apiKey, 'test-portal-key-123');
  });

  test('WebSearchTool menerima kredensial portal (backend aktif)', () {
    final tool = runtime.registry.get('web_search');
    expect(tool, isA<WebSearchTool>());
    expect((tool! as WebSearchTool).nousPortalApiKey, 'test-portal-key-123');
  });

  test('tanpa SecretRef -> browser portal fail-closed (apiKey null)', () async {
    final config = File('${temp.path}/agent-noauth.yaml');
    await config.writeAsString('''
workspace: .
storage:
  data_dir: .tiko-data-noauth
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
''');
    final plain = await TikoRuntime.create(
      configPath: config.path,
      allowInvalidConfig: true,
      env: const {},
    );
    addTearDown(() async {
      await plain.approvals.close();
      await plain.events.close();
    });
    final tool = plain.registry.get('nous_portal_browser');
    expect(tool, isA<NousPortalBrowserTool>());
    expect((tool! as NousPortalBrowserTool).apiKey, isNull);
  });
}
