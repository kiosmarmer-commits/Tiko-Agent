import 'dart:io';

import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

/// MCP config manager (GUI-P1): CRUD `mcp.servers` atomik via ConfigStore
/// + env file 0600 untuk secret header/env/oauth, tanpa secret di config
/// YAML. Validasi paritas dengan parser TikoConfig.
void main() {
  late Directory tempDir;
  late String configPath;
  late String dataDir;
  late McpConfigManager manager;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('mcp-config-test');
    configPath = '${tempDir.path}/config/agent.yaml';
    await Directory('${tempDir.path}/config').create(recursive: true);
    dataDir = '${tempDir.path}/data';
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
    manager = McpConfigManager(configPath: configPath, dataDir: dataDir);
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  test('upsert stdio menulis entry config + secret env ke env file 0600',
      () async {
    final result = await manager.upsert({
      'id': 'local-tools',
      'type': 'stdio',
      'command': 'npx',
      'args': ['-y', '@modelcontextprotocol/server-filesystem', '/tmp'],
      'allow': ['read_file', 'list_dir'],
      'risk': 'medium',
      'env': {'FS_ROOT': '/rahasia/path'},
    });
    expect(result['ok'], isTrue);
    expect(result['restart_required'], isTrue);
    expect(result['secret_env_vars'], contains('TIKO_MCP_LOCAL_TOOLS_ENV_FS_ROOT'));

    final yaml = File(configPath).readAsStringSync();
    expect(yaml.contains('/rahasia/path'), isFalse,
        reason: 'secret tidak boleh masuk config');
    expect(yaml.contains('env:TIKO_MCP_LOCAL_TOOLS_ENV_FS_ROOT'), isTrue);
    expect(yaml.contains('local-tools'), isTrue);

    final envFile = File('$dataDir/${OnboardingWizard.envFileName}');
    expect(envFile.existsSync(), isTrue);
    final stat = envFile.statSync();
    expect(stat.mode.toRadixString(8).endsWith('600'), isTrue,
        reason: 'env file wajib permission 0600');
    final envMap = OnboardingWizard.parseEnvFile(envFile.readAsStringSync());
    expect(envMap['TIKO_MCP_LOCAL_TOOLS_ENV_FS_ROOT'], '/rahasia/path');

    final (_, issues) = TikoConfig.load(configPath);
    expect(issues.where((i) => i.fatal), isEmpty, reason: '$issues');
  });

  test('upsert http dengan header plaintext -> SecretRef di config', () async {
    final result = await manager.upsert({
      'id': 'github-remote',
      'type': 'http',
      'url': 'https://mcp.github.example/api',
      'allow': ['search_repos'],
      'headers': {'Authorization': 'Bearer ghp_rahasia'},
    });
    expect(result['ok'], isTrue);

    final yaml = File(configPath).readAsStringSync();
    expect(yaml.contains('ghp_rahasia'), isFalse,
        reason: 'secret header tidak boleh masuk config');
    expect(
        yaml.contains('env:TIKO_MCP_GITHUB_REMOTE_HEADER_AUTHORIZATION'), isTrue);
    final snap = manager.snapshot();
    final entry = snap['servers']
        .firstWhere((s) => s['id'] == 'github-remote') as Map<String, dynamic>;
    expect(entry['type'], 'http');
    expect(entry['headers']['Authorization'],
        'env:TIKO_MCP_GITHUB_REMOTE_HEADER_AUTHORIZATION');
    expect(entry['protocol_version'], '2025-11-25');
  });

  test('upsert http oauth authorization_code: grant_type + secret env + parser paritas',
      () async {
    final result = await manager.upsert({
      'id': 'gmail',
      'type': 'http',
      'url': 'https://gmailmcp.googleapis.com/mcp/v1',
      'allow': ['send_email'],
      'risk': 'high',
      'oauth_grant_type': 'authorization_code',
      'oauth_client_id': 'tiko-agent.apps.googleusercontent.com',
      'oauth_client_secret': 'GOCSPX-rahasia',
      'oauth_scopes': ['https://mail.google.com/'],
      'oauth_auth_method': 'post',
    });
    expect(result['ok'], isTrue);

    final yaml = File(configPath).readAsStringSync();
    expect(yaml.contains('GOCSPX-rahasia'), isFalse,
        reason: 'secret oauth tidak boleh masuk config');
    expect(yaml.contains('grant_type'), isTrue);
    expect(
        yaml.contains('env:TIKO_MCP_GMAIL_OAUTH_SECRET'), isTrue);

    final (cfg, issues) = TikoConfig.load(configPath);
    expect(issues.where((i) => i.fatal), isEmpty, reason: '$issues');
    final server = cfg.mcpServers.single;
    expect(server.oauthGrantType, 'authorization_code');
    expect(server.hasOauth, isTrue);
    expect(server.oauthClientId, 'tiko-agent.apps.googleusercontent.com');
    expect(server.oauthClientSecretRef, 'env:TIKO_MCP_GMAIL_OAUTH_SECRET');
    expect(server.oauthAuthMethod, 'post');

    final snap = manager.snapshot();
    final entry = snap['servers']
        .firstWhere((s) => s['id'] == 'gmail') as Map<String, dynamic>;
    expect((entry['oauth'] as Map)['grant_type'], 'authorization_code');
  });

  test('upsert http oauth authorization_code: client_id URL CIMD diterima + paritas parser',
      () async {
    final result = await manager.upsert({
      'id': 'acme',
      'type': 'http',
      'url': 'https://mcp.acme.example/mcp',
      'allow': ['search'],
      'risk': 'high',
      'oauth_grant_type': 'authorization_code',
      'oauth_client_id': 'https://mcp.acme.example/.well-known/oauth-client',
    });
    expect(result['ok'], isTrue);

    final (cfg, issues) = TikoConfig.load(configPath);
    expect(issues.where((i) => i.fatal), isEmpty, reason: '$issues');
    final server =
        cfg.mcpServers.firstWhere((s) => s.id == 'acme');
    expect(server.oauthClientId,
        'https://mcp.acme.example/.well-known/oauth-client');

    expect(
      () => manager.upsert({
        'id': 'acme2',
        'type': 'http',
        'url': 'https://mcp.acme.example/mcp',
        'allow': ['search'],
        'risk': 'high',
        'oauth_grant_type': 'authorization_code',
        'oauth_client_id': 'a' * 129,
      }),
      throwsArgumentError,
    );
  });

  test('upsert http oauth device_code: wajib device_auth_url + paritas parser',
      () async {
    final result = await manager.upsert({
      'id': 'ghdev',
      'type': 'http',
      'url': 'https://mcp.githubcopilot.example.test/mcp',
      'allow': ['list_prs'],
      'risk': 'high',
      'oauth_grant_type': 'device_code',
      'oauth_device_auth_url': 'https://github.com/login/device/code',
      'oauth_token_url': 'https://github.com/login/oauth/access_token',
      'oauth_client_id': 'tiko-cli',
      'expose_prompts': false,
    });
    expect(result['ok'], isTrue);

    final (cfg, issues) = TikoConfig.load(configPath);
    expect(issues.where((i) => i.fatal), isEmpty, reason: '$issues');
    final server = cfg.mcpServers.single;
    expect(server.oauthGrantType, 'device_code');
    expect(server.hasOauth, isTrue);
    expect(
        server.oauthDeviceAuthUrl, 'https://github.com/login/device/code');
    expect(
        server.oauthTokenUrl, 'https://github.com/login/oauth/access_token');
    expect(server.oauthClientId, 'tiko-cli');
    expect(server.oauthClientSecretRef, isNull);
    expect(server.exposePrompts, isFalse);
    expect(server.exposeResources, isTrue);

    final snap = manager.snapshot();
    final entry = snap['servers']
        .firstWhere((s) => s['id'] == 'ghdev') as Map<String, dynamic>;
    expect((entry['oauth'] as Map)['grant_type'], 'device_code');
    expect((entry['oauth'] as Map)['device_auth_url'],
        'https://github.com/login/device/code');
  });

  test('upsert menolak oauth_grant_type dan auth_method tidak valid', () async {
    expect(
      () => manager.upsert({
        'id': 'srv',
        'type': 'http',
        'url': 'https://mcp.example.com/mcp',
        'allow': ['t'],
        'oauth_grant_type': 'password',
      }),
      throwsArgumentError,
    );
    expect(
      () => manager.upsert({
        'id': 'srv',
        'type': 'http',
        'url': 'https://mcp.example.com/mcp',
        'allow': ['t'],
        'oauth_grant_type': 'authorization_code',
        'oauth_auth_method': 'digest',
      }),
      throwsArgumentError,
    );
    expect(
      () => manager.upsert({
        'id': 'srv',
        'type': 'http',
        'url': 'https://mcp.example.com/mcp',
        'allow': ['t'],
        'oauth_grant_type': 'authorization_code',
        'oauth_redirect_port': 70000,
      }),
      throwsArgumentError,
    );
    expect(
      () => manager.upsert({
        'id': 'srv',
        'type': 'http',
        'url': 'https://mcp.example.com/mcp',
        'allow': ['t'],
        'oauth_grant_type': 'device_code',
        'oauth_token_url': 'https://example.com/token',
      }),
      throwsArgumentError,
      reason: 'device_code wajib device_auth_url + token_url + client_id',
    );
  });

  test('validasi menolak input tidak valid (fail-closed)', () async {
    // id tidak cocok regex config.
    expect(
      () => manager.upsert({'id': 'Bad Id', 'type': 'stdio', 'command': 'x',
          'allow': ['t']}),
      throwsArgumentError,
    );
    // stdio tanpa command.
    expect(
      () => manager.upsert({'id': 'abc', 'type': 'stdio', 'allow': ['t']}),
      throwsArgumentError,
    );
    // http tanpa url.
    expect(
      () => manager.upsert({'id': 'abc', 'type': 'http', 'allow': ['t']}),
      throwsArgumentError,
    );
    // url bukan http/https.
    expect(
      () => manager.upsert(
          {'id': 'abc', 'type': 'http', 'url': 'ftp://x', 'allow': ['t']}),
      throwsArgumentError,
    );
    // allow kosong.
    expect(
      () => manager.upsert(
          {'id': 'abc', 'type': 'stdio', 'command': 'x', 'allow': []}),
      throwsArgumentError,
    );
    // risk di luar kosakata.
    expect(
      () => manager.upsert({
            'id': 'abc',
            'type': 'stdio',
            'command': 'x',
            'allow': ['t'],
            'risk': 'low',
          }),
      throwsArgumentError,
    );
    // header protokol dilarang.
    expect(
      () => manager.upsert({
            'id': 'abc',
            'type': 'http',
            'url': 'https://x.example',
            'allow': ['t'],
            'headers': {'content-type': 'application/json'},
          }),
      throwsArgumentError,
    );
    // tidak ada yang tertulis.
    expect(manager.snapshot()['servers'], isEmpty);
  });

  test('upsert merge tidak menimpa server lain; remove + setEnabled bekerja',
      () async {
    await manager.upsert({
      'id': 'server-a',
      'type': 'stdio',
      'command': 'a',
      'allow': ['t1'],
    });
    await manager.upsert({
      'id': 'server-b',
      'type': 'stdio',
      'command': 'b',
      'allow': ['t2'],
    });

    final toggle = await manager.setEnabled('server-a', false);
    expect(toggle['ok'], isTrue);
    var snap = manager.snapshot();
    final a = snap['servers']
        .firstWhere((s) => s['id'] == 'server-a') as Map<String, dynamic>;
    final b = snap['servers']
        .firstWhere((s) => s['id'] == 'server-b') as Map<String, dynamic>;
    expect(a['enabled'], isFalse);
    expect(b['enabled'], isTrue);

    final removed = await manager.remove('server-a');
    expect(removed['ok'], isTrue);
    snap = manager.snapshot();
    expect(snap['servers'].length, 1);
    expect(snap['servers'].first['id'], 'server-b');

    // remove id tak dikenal -> StateError.
    expect(() => manager.remove('tidak-ada'), throwsStateError);
    // setEnabled id tak dikenal -> StateError.
    expect(() => manager.setEnabled('tidak-ada', true), throwsStateError);
  });

  test('upsert update server yang sudah ada tanpa duplikat', () async {
    await manager.upsert({
      'id': 'svc',
      'type': 'stdio',
      'command': 'lama',
      'allow': ['t1'],
    });
    await manager.upsert({
      'id': 'svc',
      'type': 'stdio',
      'command': 'baru',
      'allow': ['t1', 't2'],
    });
    final snap = manager.snapshot();
    expect(snap['servers'].length, 1);
    final entry = snap['servers'].first as Map<String, dynamic>;
    expect(entry['command'], 'baru');
    expect((entry['allow'] as List).length, 2);
  });

  test('cap maksimal 8 server MCP (StateError)', () async {
    for (var i = 0; i < 8; i++) {
      await manager.upsert({
        'id': 'srv-$i',
        'type': 'stdio',
        'command': 'x',
        'allow': ['t'],
      });
    }
    expect(
      () => manager.upsert({
        'id': 'srv-8',
        'type': 'stdio',
        'command': 'x',
        'allow': ['t'],
      }),
      throwsStateError,
    );
    // Update server ke-8 yang sudah ada tetap boleh.
    final result = await manager.upsert({
      'id': 'srv-7',
      'type': 'stdio',
      'command': 'y',
      'allow': ['t'],
    });
    expect(result['ok'], isTrue);
  });
}
