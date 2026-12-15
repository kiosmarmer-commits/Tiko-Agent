import 'dart:io';

import 'package:agent_core/agent_core.dart' show EgressMode;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  group('TikoConfig', () {
    test('valid config resolves providers.default_chat', () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  default_chat: local
  chat:
    local:
      type: openai_compat
      base_url: "http://127.0.0.1:11434/v1"
      model: m
''');
      expect(issues, isEmpty);
      expect(cfg.defaultProvider, 'local');
      expect(cfg.providers['local']!.type, 'openai_compat');
    });

    test('features section wires image generation and vision flags', () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
features:
  image_generation: true
  video_generation: true
  vision: true
  fal_api_key: "env:FAL_KEY"
  openai_api_key: "env:OPENAI_API_KEY"
''');
      expect(issues, isEmpty);
      expect(cfg.enableImageGeneration, isTrue);
      expect(cfg.enableVideoGeneration, isTrue);
      expect(cfg.enableVision, isTrue);
      expect(cfg.falApiKeyRef, 'env:FAL_KEY');
      expect(cfg.openaiApiKeyRef, 'env:OPENAI_API_KEY');
    });

    test('features flags default to false and reject raw secrets', () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
features:
  fal_api_key: "fal-sk-live-123"
''');
      expect(cfg.enableImageGeneration, isFalse);
      expect(cfg.enableVision, isFalse);
      expect(cfg.falApiKeyRef, isNull);
      expect(issues.any((i) => i.path == 'features.fal_api_key'), isTrue);
    });

    test('duplicate keys are rejected by the real YAML parser', () {
      final (_, issues) = TikoConfig.parse('storage:\n  a: 1\nstorage:\n  b: 2\n');
      expect(issues.any((i) => i.fatal), isTrue);
    });

    test('raw secrets in file are rejected; env SecretRef accepted', () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  default_chat: c
  chat:
    c:
      type: openai_compat
      api_key: "sk-live-123"
''');
      expect(issues.any((i) => i.path.endsWith('api_key')), isTrue);
      expect(cfg.providers.containsKey('c'), isFalse);

      final (ok, issues2) = TikoConfig.parse('''
providers:
  default_chat: c
  chat:
    c:
      type: openai_compat
      api_key: "env:MY_KEY"
''');
      expect(issues2, isEmpty);
      expect(ok.providers['c']!.apiKeyRef, 'env:MY_KEY');
      expect(TikoConfig.resolveSecretRef('env:MY_KEY', env: {'MY_KEY': 'v'}), 'v');
      expect(TikoConfig.resolveSecretRef('env:NOPE', env: {}), isNull);
    });

    test('wrong provider scalar types are validation errors, not parse crashes', () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  default_chat: local
  chat:
    local:
      type: openai_compat
      base_url: 123
      model: false
      enabled: 2
''');
      expect(issues.where((issue) => issue.fatal).length, greaterThanOrEqualTo(3));
      expect(cfg.providers.containsKey('mock'), isTrue);
    });

    test('invalid agent budgets and provider URLs are rejected', () {
      final (_, issues) = TikoConfig.parse('''
agent:
  max_iterations: 0
  max_tokens_per_task: huge
  max_wall_clock_sec: -1
  max_tool_calls: 100000000
providers:
  default_chat: local
  chat:
    local:
      type: openai_compat
      base_url: "file:///etc/passwd"
      model: qwen
''');
      final paths = issues.map((issue) => issue.path).toSet();
      expect(paths, contains('agent.max_iterations'));
      expect(paths, contains('agent.max_tokens_per_task'));
      expect(paths, contains('agent.max_wall_clock_sec'));
      expect(paths, contains('agent.max_tool_calls'));
      expect(paths, contains('providers.chat.local.base_url'));
    });

    test('invalid API port is reported and safely falls back', () {
      final (cfg, issues) = TikoConfig.parse('''
api:
  port: 70000
''');
      expect(issues.any((issue) => issue.path == 'api.port'), isTrue);
      expect(cfg.apiPort, 8787);
    });

    test('unknown provider type and missing default are reported', () {
      final (_, issues) = TikoConfig.parse('''
providers:
  default_chat: missing
  chat:
    x:
      type: quantum
''');
      expect(issues.length, greaterThanOrEqualTo(2));
    });

    test('setup YAML uses canonical mock provider schema', () {
      final (cfg, issues) = TikoConfig.parse(TikoConfig.setupYaml(
        provider: 'mock',
        workspace: '/tmp/tiko workspace',
      ));
      expect(issues, isEmpty);
      expect(cfg.defaultProvider, 'mock');
      expect(cfg.providers['mock']?.enabled, isTrue);
      expect(cfg.providers['ollama_local']?.enabled, isFalse);
      expect(cfg.workspace, '/tmp/tiko workspace');
      expect(cfg.dbPath, 'data/agent.db');
    });

    test('MCP requires unique id, explicit allowlist and minimum risk', () {
      final (_, missingAllow) = TikoConfig.parse('''
mcp:
  servers:
    - id: local
      command: python3
      args: [server.py]
''');
      expect(missingAllow.any((issue) => issue.path.endsWith('.allow')), isTrue);

      final (cfg, validIssues) = TikoConfig.parse('''
mcp:
  servers:
    - id: local
      command: python3
      args: [server.py]
      allow: [read_file, list_directory]
      risk: high
      env:
        API_KEY: env:MCP_API_KEY
''');
      expect(validIssues.where((issue) => issue.fatal), isEmpty);
      expect(cfg.mcpServers, hasLength(1));
      expect(cfg.mcpServers.single.allow, ['read_file', 'list_directory']);
      expect(cfg.mcpServers.single.environmentRefs['API_KEY'], 'env:MCP_API_KEY');
    });

    test('mcp oauth authorization_code: PKCE + DCR, token_url/client_id opsional', () {
      final (cfg, issues) = TikoConfig.parse('''
mcp:
  servers:
    - id: gmail
      type: http
      url: https://gmailmcp.googleapis.com/mcp/v1
      allow: [send_email]
      risk: high
      oauth:
        grant_type: authorization_code
        scopes: [https://mail.google.com/]
        redirect_port: 8765
        auth_method: post
''');
      expect(issues.where((issue) => issue.fatal), isEmpty, reason: '$issues');
      final server = cfg.mcpServers.single;
      expect(server.oauthGrantType, 'authorization_code');
      expect(server.hasOauth, isTrue,
          reason: 'authorization_code aktif tanpa token_url/client_id (DCR)');
      expect(server.oauthTokenUrl, isNull);
      expect(server.oauthClientId, isNull);
      expect(server.oauthRedirectPort, 8765);
      expect(server.oauthAuthMethod, 'post');
      expect(server.oauthUseDiscovery, isTrue);
      expect(server.oauthUsePkce, isTrue);
      expect(server.oauthScopes, ['https://mail.google.com/']);
    });

    test('mcp oauth authorization_code: endpoint manual + secret SecretRef', () {
      final (cfg, issues) = TikoConfig.parse('''
mcp:
  servers:
    - id: notion
      type: http
      url: https://mcp.notion.com/mcp
      allow: [search]
      risk: high
      oauth:
        grant_type: authorization_code
        server_url: https://mcp.notion.com/mcp
        authorization_url: https://mcp.notion.com/authorize
        registration_url: https://mcp.notion.com/register
        client_id: tiko-agent
        client_secret: env:NOTION_OAUTH_SECRET
        use_pkce: false
''');
      expect(issues.where((issue) => issue.fatal), isEmpty, reason: '$issues');
      final server = cfg.mcpServers.single;
      expect(server.oauthGrantType, 'authorization_code');
      expect(server.oauthServerUrl, 'https://mcp.notion.com/mcp');
      expect(server.oauthAuthorizationUrl, 'https://mcp.notion.com/authorize');
      expect(server.oauthRegistrationUrl, 'https://mcp.notion.com/register');
      expect(server.oauthClientId, 'tiko-agent');
      expect(server.oauthClientSecretRef, 'env:NOTION_OAUTH_SECRET');
      expect(server.oauthUsePkce, isFalse);
    });

    test('mcp oauth authorization_code: client_id URL CIMD diterima, mentah >128 ditolak', () {
      final (cfg, issues) = TikoConfig.parse('''
mcp:
  servers:
    - id: acme
      type: http
      url: https://mcp.acme.example/mcp
      allow: [search]
      risk: high
      oauth:
        grant_type: authorization_code
        client_id: https://mcp.acme.example/.well-known/oauth-client
''');
      expect(issues.where((issue) => issue.fatal), isEmpty, reason: '$issues');
      expect(cfg.mcpServers.single.oauthClientId,
          'https://mcp.acme.example/.well-known/oauth-client');

      final (_, badLen) = TikoConfig.parse('''
mcp:
  servers:
    - id: acme
      type: http
      url: https://mcp.acme.example/mcp
      allow: [search]
      risk: high
      oauth:
        grant_type: authorization_code
        client_id: ${'a' * 129}
''');
      expect(
          badLen.any((i) =>
              i.fatal && i.path == 'mcp.servers[0].oauth.client_id'),
          isTrue,
          reason: '$badLen');

      final (_, badUrl) = TikoConfig.parse('''
mcp:
  servers:
    - id: acme
      type: http
      url: https://mcp.acme.example/mcp
      allow: [search]
      risk: high
      oauth:
        grant_type: authorization_code
        client_id: https://user@acme.example/client#frag
''');
      expect(
          badUrl.any((i) =>
              i.fatal && i.path == 'mcp.servers[0].oauth.client_id'),
          isTrue,
          reason: '$badUrl');
    });

    test('mcp oauth device_code: device_auth_url + token_url + client_id, '
        'secret opsional', () {
      final (cfg, issues) = TikoConfig.parse('''
mcp:
  servers:
    - id: ghdev
      type: http
      url: https://mcp.githubcopilot.example.test/mcp
      allow: [list_prs]
      risk: high
      expose_prompts: false
      oauth:
        grant_type: device_code
        device_auth_url: https://github.com/login/device/code
        token_url: https://github.com/login/oauth/access_token
        client_id: tiko-cli
        scopes: [repo]
''');
      expect(issues.where((issue) => issue.fatal), isEmpty, reason: '$issues');
      final server = cfg.mcpServers.single;
      expect(server.oauthGrantType, 'device_code');
      expect(server.hasOauth, isTrue);
      expect(
          server.oauthDeviceAuthUrl, 'https://github.com/login/device/code');
      expect(
          server.oauthTokenUrl, 'https://github.com/login/oauth/access_token');
      expect(server.oauthClientId, 'tiko-cli');
      expect(server.oauthClientSecretRef, isNull);
      expect(server.oauthScopes, ['repo']);
      expect(server.exposePrompts, isFalse);
      expect(server.exposeResources, isTrue);
    });

    test('mcp oauth device_code: tanpa device_auth_url ditolak; expose flag '
        'non-bool ditolak', () {
      final (badDevice, deviceIssues) = TikoConfig.parse('''
mcp:
  servers:
    - id: srv
      type: http
      url: https://mcp.example.com/mcp
      allow: [t]
      oauth:
        grant_type: device_code
        token_url: https://example.com/token
        client_id: tiko-cli
''');
      expect(
          deviceIssues.map((i) => i.path),
          contains('mcp.servers[0].oauth.device_auth_url'));
      expect(badDevice.mcpServers, isEmpty);

      final (badFlag, flagIssues) = TikoConfig.parse('''
mcp:
  servers:
    - id: srv
      type: http
      url: https://mcp.example.com/mcp
      allow: [t]
      expose_resources: "yes"
''');
      expect(
          flagIssues.map((i) => i.path),
          contains('mcp.servers[0].expose_resources'));
      expect(badFlag.mcpServers, isEmpty);
    });

    test('mcp oauth: grant_type/redirect_port/auth_method tidak valid ditolak', () {
      final (badGrant, grantIssues) = TikoConfig.parse('''
mcp:
  servers:
    - id: srv
      type: http
      url: https://mcp.example.com/mcp
      allow: [t]
      oauth:
        grant_type: password
''');
      expect(
          grantIssues.map((i) => i.path),
          contains('mcp.servers[0].oauth.grant_type'));
      expect(badGrant.mcpServers, isEmpty);

      final (badPort, portIssues) = TikoConfig.parse('''
mcp:
  servers:
    - id: srv
      type: http
      url: https://mcp.example.com/mcp
      allow: [t]
      oauth:
        grant_type: authorization_code
        redirect_port: 70000
''');
      expect(
          portIssues.map((i) => i.path),
          contains('mcp.servers[0].oauth.redirect_port'));
      expect(badPort.mcpServers, isEmpty);

      final (badMethod, methodIssues) = TikoConfig.parse('''
mcp:
  servers:
    - id: srv
      type: http
      url: https://mcp.example.com/mcp
      allow: [t]
      oauth:
        grant_type: authorization_code
        auth_method: digest
''');
      expect(
          methodIssues.map((i) => i.path),
          contains('mcp.servers[0].oauth.auth_method'));
      expect(badMethod.mcpServers, isEmpty);
    });

    test('mcp oauth client_credentials: tetap wajib token_url + client_id + secret', () {
      final (_, issues) = TikoConfig.parse('''
mcp:
  servers:
    - id: m2m
      type: http
      url: https://mcp.example.com/mcp
      allow: [t]
      oauth:
        token_url: https://mcp.example.com/token
''');
      expect(issues.map((i) => i.path),
          containsAll(['mcp.servers[0].oauth.client_id', 'mcp.servers[0].oauth.client_secret']));
    });

    test('mcp.answer_server_requests: default false, override boolean (C2)', () {
      final (defaults, defaultIssues) = TikoConfig.parse('''
mcp:
  servers: []
''');
      expect(defaultIssues.where((issue) => issue.fatal), isEmpty);
      expect(defaults.mcpAnswerServerRequests, isFalse);

      final (cfg, issues) = TikoConfig.parse('''
mcp:
  answer_server_requests: true
  servers: []
''');
      expect(issues.where((issue) => issue.fatal), isEmpty);
      expect(cfg.mcpAnswerServerRequests, isTrue);

      final (bad, badIssues) = TikoConfig.parse('''
mcp:
  answer_server_requests: "yes"
  servers: []
''');
      expect(bad.mcpAnswerServerRequests, isFalse,
          reason: 'nilai tidak valid jatuh ke default');
      expect(badIssues.map((i) => i.path), contains('mcp.answer_server_requests'));
    });

    test('script.self_repair: default false, override boolean (D3)', () {
      final (defaults, defaultIssues) = TikoConfig.parse('''
mcp:
  servers: []
''');
      expect(defaultIssues.where((issue) => issue.fatal), isEmpty);
      expect(defaults.scriptSelfRepair, isFalse);

      final (cfg, issues) = TikoConfig.parse('''
script:
  self_repair: true
mcp:
  servers: []
''');
      expect(issues.where((issue) => issue.fatal), isEmpty);
      expect(cfg.scriptSelfRepair, isTrue);

      final (bad, badIssues) = TikoConfig.parse('''
script:
  self_repair: "on"
mcp:
  servers: []
''');
      expect(bad.scriptSelfRepair, isFalse,
          reason: 'nilai tidak valid jatuh ke default');
      expect(badIssues.map((i) => i.path), contains('script.self_repair'));
    });

    test('sandbox.allow_host_exec: default false, hanya true yang mengaktifkan (F1)', () {
      final (defaults, defaultIssues) = TikoConfig.parse('''
mcp:
  servers: []
''');
      expect(defaultIssues.where((issue) => issue.fatal), isEmpty);
      expect(defaults.sandboxAllowHostExec, isFalse);

      final (cfg, issues) = TikoConfig.parse('''
sandbox:
  allow_host_exec: true
mcp:
  servers: []
''');
      expect(issues.where((issue) => issue.fatal), isEmpty);
      expect(cfg.sandboxAllowHostExec, isTrue);

      final (off, offIssues) = TikoConfig.parse('''
sandbox:
  allow_host_exec: "on"
mcp:
  servers: []
''');
      expect(offIssues.where((issue) => issue.fatal), isEmpty);
      expect(off.sandboxAllowHostExec, isFalse,
          reason: 'nilai non-bool jatuh ke default false');
    });

    test('agent.edit_loop_verify & agent.ide_integration: default false, hanya true (F2)', () {
      final (defaults, defaultIssues) = TikoConfig.parse('''
mcp:
  servers: []
''');
      expect(defaultIssues.where((issue) => issue.fatal), isEmpty);
      expect(defaults.agentEditLoopVerify, isFalse);
      expect(defaults.agentIdeIntegration, isFalse);

      final (cfg, issues) = TikoConfig.parse('''
agent:
  edit_loop_verify: true
  ide_integration: true
mcp:
  servers: []
''');
      expect(issues.where((issue) => issue.fatal), isEmpty);
      expect(cfg.agentEditLoopVerify, isTrue);
      expect(cfg.agentIdeIntegration, isTrue);

      final (off, offIssues) = TikoConfig.parse('''
agent:
  edit_loop_verify: "on"
  ide_integration: 1
mcp:
  servers: []
''');
      expect(offIssues.where((issue) => issue.fatal), isEmpty);
      expect(off.agentEditLoopVerify, isFalse,
          reason: 'nilai non-bool jatuh ke default false');
      expect(off.agentIdeIntegration, isFalse,
          reason: 'nilai non-bool jatuh ke default false');
    });

    test('security.token_anomaly: default false, bentuk ringkas & mapping (E1)', () {
      final (defaults, defaultIssues) = TikoConfig.parse('''
mcp:
  servers: []
''');
      expect(defaultIssues.where((issue) => issue.fatal), isEmpty);
      expect(defaults.tokenAnomaly.enabled, isFalse);

      // Bentuk ringkas: boolean.
      final (simple, simpleIssues) = TikoConfig.parse('''
security:
  token_anomaly: true
mcp:
  servers: []
''');
      expect(simpleIssues.where((issue) => issue.fatal), isEmpty);
      expect(simple.tokenAnomaly.enabled, isTrue);
      expect(simple.tokenAnomaly.minSamples, 5);

      // Bentuk mapping dengan override.
      final (cfg, issues) = TikoConfig.parse('''
security:
  token_anomaly:
    enabled: true
    min_samples: 3
    window_size: 20
    z_multiplier: 2.5
    min_spike_ratio: 4.0
    cooldown_minutes: 15
    max_quarantines_per_day: 1
mcp:
  servers: []
''');
      expect(issues.where((issue) => issue.fatal), isEmpty);
      expect(cfg.tokenAnomaly.enabled, isTrue);
      expect(cfg.tokenAnomaly.minSamples, 3);
      expect(cfg.tokenAnomaly.windowSize, 20);
      expect(cfg.tokenAnomaly.zMultiplier, 2.5);
      expect(cfg.tokenAnomaly.minSpikeRatio, 4.0);
      expect(cfg.tokenAnomaly.cooldownMinutes, 15);
      expect(cfg.tokenAnomaly.maxQuarantinesPerDay, 1);

      // Nilai tidak valid -> ConfigIssue + fallback default.
      final (bad, badIssues) = TikoConfig.parse('''
security:
  token_anomaly:
    enabled: "yes"
    min_samples: 1
    z_multiplier: "besar"
mcp:
  servers: []
''');
      expect(bad.tokenAnomaly.enabled, isFalse,
          reason: 'nilai tidak valid jatuh ke default');
      expect(bad.tokenAnomaly.minSamples, 5);
      expect(bad.tokenAnomaly.zMultiplier, 3.0);
      expect(
        badIssues.map((i) => i.path),
        containsAll([
          'security.token_anomaly.enabled',
          'security.token_anomaly.min_samples',
          'security.token_anomaly.z_multiplier',
        ]),
      );
    });

    test('memory.idle_consolidation: default false, mapping & invalid (E2)', () {
      final (defaults, defaultIssues) = TikoConfig.parse('''
mcp:
  servers: []
''');
      expect(defaultIssues.where((issue) => issue.fatal), isEmpty);
      expect(defaults.idleConsolidation.enabled, isFalse);

      final (cfg, issues) = TikoConfig.parse('''
memory:
  idle_consolidation:
    enabled: true
    idle_turns: 10
    min_candidates: 3
    max_entries_per_batch: 15
    max_summaries_per_day: 4
    max_retention: 0.3
    max_output_facts: 5
mcp:
  servers: []
''');
      expect(issues.where((issue) => issue.fatal), isEmpty);
      expect(cfg.idleConsolidation.enabled, isTrue);
      expect(cfg.idleConsolidation.idleTurns, 10);
      expect(cfg.idleConsolidation.minCandidates, 3);
      expect(cfg.idleConsolidation.maxEntriesPerBatch, 15);
      expect(cfg.idleConsolidation.maxSummariesPerDay, 4);
      expect(cfg.idleConsolidation.maxRetention, 0.3);
      expect(cfg.idleConsolidation.maxOutputFacts, 5);

      final (bad, badIssues) = TikoConfig.parse('''
memory:
  idle_consolidation:
    enabled: 1
    idle_turns: 0
    max_retention: "tinggi"
mcp:
  servers: []
''');
      expect(bad.idleConsolidation.enabled, isFalse);
      expect(bad.idleConsolidation.idleTurns, 25);
      expect(bad.idleConsolidation.maxRetention, 0.5);
      expect(
        badIssues.map((i) => i.path),
        containsAll([
          'memory.idle_consolidation.enabled',
          'memory.idle_consolidation.idle_turns',
          'memory.idle_consolidation.max_retention',
        ]),
      );
    });

    test('security.egress: default tanpa pembatasan, mapping, dan invalid', () {
      final (defaults, defaultIssues) = TikoConfig.parse('''
mcp:
  servers: []
''');
      expect(defaultIssues.where((issue) => issue.fatal), isEmpty);
      expect(defaults.egressPolicy.isEmpty, isTrue);

      // Mapping lengkap: default deny + rule allowlist + global deny.
      final (cfg, issues) = TikoConfig.parse('''
security:
  egress:
    default: deny
    deny_hosts:
      - "*.internal"
    tools:
      http_request:
        allow:
          - api.example.com
          - "*.cdn.example.com"
      web_search: true
mcp:
  servers: []
''');
      expect(issues.where((issue) => issue.fatal), isEmpty);
      expect(cfg.egressPolicy.isEmpty, isFalse);
      expect(cfg.egressPolicy.defaultMode, EgressMode.deny);
      expect(
        cfg.egressPolicy.check('http_request', 'https://api.example.com/v1'),
        isNull,
      );
      expect(
        cfg.egressPolicy.check('http_request', 'https://x.cdn.example.com/a'),
        isNull,
      );
      expect(
        cfg.egressPolicy.check('http_request', 'https://evil.com'),
        isNotNull,
      );
      expect(
        cfg.egressPolicy.check('web_search', 'https://anything.com'),
        isNotNull,
      );
      expect(
        cfg.egressPolicy.check('feed_check', 'https://x.internal/feed'),
        isNotNull,
      );

      // Nilai tidak valid -> issue + fallback tanpa pembatasan.
      final (bad, badIssues) = TikoConfig.parse('''
security:
  egress:
    default: blokir
    deny_hosts:
      - "https://bukan-host"
    tools:
      http_request:
        block_all: "ya"
mcp:
  servers: []
''');
      expect(bad.egressPolicy.isEmpty, isTrue);
      expect(
        badIssues.map((i) => i.path),
        containsAll([
          'security.egress.default',
          'security.egress.deny_hosts',
          'security.egress.tools.http_request.block_all',
        ]),
      );
    });

    test('MCP HTTP protocol version has a default and accepts an override', () {
      final (defaults, defaultIssues) = TikoConfig.parse('''
mcp:
  servers:
    - id: remote
      type: http
      url: https://mcp.example.test/mcp
      allow: [ping]
      risk: high
''');
      expect(defaultIssues.where((issue) => issue.fatal), isEmpty);
      expect(defaults.mcpServers.single.protocolVersion, '2025-11-25');
      expect(defaults.mcpServers.single.maxReadRetries, 2);

      final (configured, configuredIssues) = TikoConfig.parse('''
mcp:
  servers:
    - id: remote
      type: http
      url: https://mcp.example.test/mcp
      protocol_version: '2025-06-18'
      max_read_retries: 1
      allow: [ping]
      risk: high
''');
      expect(configuredIssues.where((issue) => issue.fatal), isEmpty);
      expect(configured.mcpServers.single.protocolVersion, '2025-06-18');
      expect(configured.mcpServers.single.maxReadRetries, 1);
    });

    test('MCP HTTP URL rejects embedded credentials and fragments', () {
      final (_, credentials) = TikoConfig.parse('''
mcp:
  servers:
    - id: remote
      type: http
      url: https://user:password@mcp.example.test/mcp
      allow: [ping]
      risk: high
''');
      expect(credentials.any((issue) => issue.path.endsWith('.url')), isTrue);

      final (_, fragment) = TikoConfig.parse('''
mcp:
  servers:
    - id: remote
      type: http
      url: https://mcp.example.test/mcp#token
      allow: [ping]
      risk: high
''');
      expect(fragment.any((issue) => issue.path.endsWith('.url')), isTrue);
    });

    test('MCP protocol version rejects malformed version and stdio use', () {
      final (_, invalidHttp) = TikoConfig.parse('''
mcp:
  servers:
    - id: remote
      type: http
      url: https://mcp.example.test/mcp
      protocol_version: latest
      allow: [ping]
      risk: high
''');
      expect(invalidHttp.any((issue) => issue.path.endsWith('.protocol_version')),
          isTrue);

      final (_, invalidStdio) = TikoConfig.parse('''
mcp:
  servers:
    - id: local
      type: stdio
      command: python3
      protocol_version: '2025-06-18'
      max_read_retries: 1
      allow: [ping]
      risk: high
''');
      expect(invalidStdio.any((issue) => issue.path.endsWith('.protocol_version')),
          isTrue);
    });

    test('MCP HTTP read-only retry count is bounded and typed', () {
      final (_, tooMany) = TikoConfig.parse('''
mcp:
  servers:
    - id: remote
      type: http
      url: https://mcp.example.test/mcp
      max_read_retries: 4
      allow: [ping]
      risk: high
''');
      expect(tooMany.any((issue) => issue.path.endsWith('.max_read_retries')), isTrue);

      final (_, wrongType) = TikoConfig.parse('''
mcp:
  servers:
    - id: remote
      type: http
      url: https://mcp.example.test/mcp
      max_read_retries: many
      allow: [ping]
      risk: high
''');
      expect(wrongType.any((issue) => issue.path.endsWith('.max_read_retries')), isTrue);
    });

    test('MCP config rejects reserved protocol headers', () {
      final (_, issues) = TikoConfig.parse('''
mcp:
  servers:
    - id: remote
      type: http
      url: https://mcp.example.test/mcp
      allow: [ping]
      risk: high
      headers:
        Accept: env:MCP_ACCEPT
''');
      expect(issues.any((issue) => issue.path.endsWith('.headers')), isTrue);
    });

    test('MCP config rejects raw secrets, low risk and duplicate server ids', () {
      final (_, issues) = TikoConfig.parse('''
mcp:
  servers:
    - id: local
      command: python3
      allow: [ping]
      risk: low
      env:
        API_KEY: "super-secret"
    - id: local
      command: python3
      allow: [ping]
      risk: high
''');
      final paths = issues.where((issue) => issue.fatal).map((issue) => issue.path).toSet();
      expect(paths, contains('mcp.servers[0].risk'));
      expect(paths, contains('mcp.servers[0].env'));
      expect(paths, contains('mcp.servers[1].id'));
    });

    test('setup YAML quotes workspace paths containing YAML punctuation', () {
      const workspace = r'C:\Users\agent\work #1 "project"';
      final (cfg, issues) = TikoConfig.parse(
        TikoConfig.setupYaml(provider: 'mock', workspace: workspace),
      );
      expect(issues.where((issue) => issue.fatal), isEmpty);
      expect(cfg.workspace, workspace);
    });

    test('setup rejects an empty workspace path', () {
      expect(
        () => TikoConfig.setupYaml(workspace: '  '),
        throwsArgumentError,
      );
    });

    test('setup YAML selects Ollama native provider', () {
      final (cfg, issues) = TikoConfig.parse(
        TikoConfig.setupYaml(provider: 'ollama'),
      );
      expect(issues, isEmpty);
      expect(cfg.defaultProvider, 'ollama_local');
      expect(cfg.providers['ollama_local']?.type, 'ollama_native');
      expect(cfg.providers['ollama_local']?.enabled, isTrue);
      expect(cfg.providers['mock']?.enabled, isFalse);
    });

    test('setup rejects unsupported provider choices', () {
      expect(
        () => TikoConfig.setupYaml(provider: 'unknown'),
        throwsArgumentError,
      );
    });

    test('missing config file falls back to a runnable mock provider', () async {
      final temp = await Directory.systemTemp.createTemp('tiko_missing_config_');
      addTearDown(() => temp.delete(recursive: true));
      final (cfg, issues) = TikoConfig.load('${temp.path}/missing.yaml');
      expect(issues.every((issue) => !issue.fatal), isTrue);
      expect(cfg.defaultProvider, 'mock');
      expect(cfg.providers['mock']?.enabled, isTrue);
    });

    test('empty config falls back to mock', () {
      final (cfg, _) = TikoConfig.parse('');
      expect(cfg.defaultProvider, 'mock');
    });

    test('providers.tiers memetakan tier ke provider dan divalidasi', () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  default_chat: kecil
  tiers:
    1: kecil
    3: besar
  chat:
    kecil:
      type: mock
    besar:
      type: mock
''');
      expect(issues, isEmpty);
      expect(cfg.tierProviders[1], 'kecil');
      expect(cfg.tierProviders[3], 'besar');
      expect(cfg.tierProviders.containsKey(2), isFalse);

      final (_, badIssues) = TikoConfig.parse('''
providers:
  default_chat: kecil
  tiers:
    0: kecil
    2: hantu
  chat:
    kecil:
      type: mock
''');
      final paths = badIssues.map((issue) => issue.path).toSet();
      expect(paths, contains('providers.tiers.0'));
      expect(paths, contains('providers.tiers.2'));

      final (_, scalarIssues) = TikoConfig.parse('''
providers:
  default_chat: kecil
  tiers: oops
  chat:
    kecil:
      type: mock
''');
      expect(
        scalarIssues.any((issue) => issue.path == 'providers.tiers'),
        isTrue,
      );
    });

    test('shipped config/agent.yaml is valid', () {
      final f = File('../../config/agent.yaml');
      if (!f.existsSync()) return; // run from another cwd
      final (_, issues) = TikoConfig.parse(f.readAsStringSync());
      expect(issues.where((i) => i.fatal), isEmpty);
    });
  });

  test('ConfigStore round-trips quoted and Windows-style path values', () async {
    final temp = await Directory.systemTemp.createTemp('tiko_config_quote_');
    addTearDown(() => temp.delete(recursive: true));
    final configPath = '${temp.path}/agent.yaml';
    await File(configPath).writeAsString(TikoConfig.setupYaml());
    final store = ConfigStore(
      configPath: configPath,
      revisionsDir: '${temp.path}/revisions',
    );
    const value = r'C:\workspace\a "quoted" # project';
    final result = await store.setPath('workspace', value);
    expect(result.issues.where((issue) => issue.fatal), isEmpty);
    final (cfg, issues) = TikoConfig.load(configPath);
    expect(issues.where((issue) => issue.fatal), isEmpty);
    expect(cfg.workspace, value);
  });

  test('DaemonManager.launchPlan memilih binary bundled vs dart run', () {
    final temp = Directory.systemTemp.createTempSync('tiko_launch_plan');
    addTearDown(() => temp.deleteSync(recursive: true));
    final bin = File('${temp.path}/agentd')..writeAsStringSync('#!/bin/sh\n');

    // Binary ada → spawn langsung binary, tanpa dart run.
    final bundled = DaemonManager.launchPlan(
      dataDir: '${temp.path}/data',
      apiPort: 8787,
      configPath: '${temp.path}/config/agent.yaml',
      safe: true,
      agentdBinary: bin.path,
      workspaceRoot: temp.path,
    );
    expect(bundled.exe, bin.path);
    expect(bundled.args, ['--api']);
    expect(bundled.workingDir, temp.path);

    // Binary tidak ada → fallback dart run di repo root.
    final dev = DaemonManager.launchPlan(
      dataDir: '${temp.path}/data',
      apiPort: 8787,
      configPath: 'config/agent.yaml',
      safe: true,
      agentdBinary: '${temp.path}/tidak-ada',
    );
    expect(dev.exe, 'dart');
    expect(dev.args, ['run', 'apps/agentd/bin/agentd.dart', '--api']);
    expect(dev.workingDir, isNotNull);

    // unsafe menambahkan --no-safe di kedua mode.
    final unsafe = DaemonManager.launchPlan(
      dataDir: '${temp.path}/data',
      apiPort: 8787,
      configPath: 'config/agent.yaml',
      safe: false,
      agentdBinary: bin.path,
    );
    expect(unsafe.args, ['--api', '--no-safe']);
  });

  test('DaemonManager generates a cryptographically random token shape', () {
    final manager = DaemonManager(dataDir: 'data', apiPort: 8787);
    final tokenA = manager.envToken();
    final tokenB = manager.envToken();
    expect(tokenA, hasLength(64));
    expect(tokenA, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(tokenB, hasLength(64));
    expect(tokenB, isNot(tokenA));
  });

  test('ApiTokenStore persists and reads token without exposing it in config', () async {
    final temp = await Directory.systemTemp.createTemp('tiko_api_token_');
    addTearDown(() => temp.delete(recursive: true));
    const token = '0123456789abcdef0123456789abcdef';
    await ApiTokenStore.write(temp.path, token);
    expect(await ApiTokenStore.read(temp.path, environment: {}), token);
    expect(await ApiTokenStore.read(temp.path, environment: {'API_TOKEN': 'env-token'}), 'env-token');
    expect(await File(ApiTokenStore.pathFor(temp.path)).exists(), isTrue);
  });

  test('DaemonManager stops only through authenticated daemon shutdown API', () async {
    final temp = await Directory.systemTemp.createTemp('tiko_daemon_stop_');
    addTearDown(() => temp.delete(recursive: true));
    const token = '0123456789abcdef0123456789abcdef';
    await ApiTokenStore.write(temp.path, token);

    final lock = RuntimeLock('${temp.path}/tiko.lock');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (request.uri.path == '/v1/shutdown' &&
          request.headers.value(HttpHeaders.authorizationHeader) == 'Bearer $token') {
        request.response.statusCode = 200;
        request.response.write('{"ok":true}');
        await request.response.close();
        await lock.release();
      } else if (request.uri.path == '/health') {
        request.response.write('{"ok":true}');
        await request.response.close();
      } else {
        request.response.statusCode = 401;
        await request.response.close();
      }
    });
    addTearDown(server.close);
    await lock.acquire(profile: 'test', version: '1', port: server.port);

    final manager = DaemonManager(dataDir: temp.path, apiPort: server.port);
    final result = await manager.stop();
    expect(result['stopped'], isTrue);
    expect(result['pid'], pid);
    expect(await lock.read(), isNull);
  }, skip: Platform.isWindows);

  test('DaemonManager.tailLog mengembalikan baris akhir, null bila kosong/absen', () {
    final temp = Directory.systemTemp.createTempSync('tiko_taillog_');
    addTearDown(() => temp.deleteSync(recursive: true));

    expect(DaemonManager.tailLog('${temp.path}/tidak-ada.log'), isNull);

    final log = File('${temp.path}/daemon.log');
    log.writeAsStringSync('  \n');
    expect(DaemonManager.tailLog(log.path), isNull);

    log.writeAsStringSync(
      List.generate(60, (i) => 'baris-${i + 1}').join('\n'),
    );
    final tail = DaemonManager.tailLog(log.path, maxLines: 10);
    expect(tail, isNotNull);
    expect(tail!.split('\n'), hasLength(10));
    expect(tail, contains('baris-60'));
    expect(tail, isNot(contains('baris-50')));

    log.writeAsStringSync('a\nb\n');
    expect(DaemonManager.tailLog(log.path), 'a\nb');
  });

  test('DaemonManager.start proses mati awal → action exited + tail log di detail',
      () async {
    final temp = await Directory.systemTemp.createTemp('tiko_daemon_fail_');
    addTearDown(() => temp.delete(recursive: true));

    final bin = File('${temp.path}/agentd-fail')..writeAsStringSync(
      '#!/bin/sh\necho "err: config agent.yaml tidak valid" >&2\nexit 3\n',
    );
    await Process.run('chmod', ['+x', bin.path]);

    final manager = DaemonManager(
      dataDir: '${temp.path}/data',
      apiPort: 8787,
      configPath: 'config/agent.yaml',
      agentdBinary: bin.path,
      workspaceRoot: temp.path,
    );
    final result = await manager.start();
    expect(result['running'], isFalse);
    expect(result['action'], 'exited');
    final detail = result['detail'] as String;
    expect(detail, contains('proses daemon berakhir sebelum siap'));
    expect(detail, contains('err: config agent.yaml tidak valid'));
  }, skip: Platform.isWindows);



  group('RuntimeLock', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('tiko_lock_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('acquire, read, release', () async {
      final l = RuntimeLock('${tmp.path}/tiko.lock');
      await l.acquire(profile: 'p', version: '1', port: 8787);
      expect((await l.read())!.port, 8787);
      await l.release();
      expect(await l.read(), isNull);
    });

    test('stale lock (dead pid) is reclaimed', () async {
      File('${tmp.path}/tiko.lock').writeAsStringSync(
        '{"pid": 2147483646, "port": 1, "profile": "p", "version": "0", '
        '"started_at": "2026-01-01T00:00:00Z"}',
      );
      final l = RuntimeLock('${tmp.path}/tiko.lock');
      await l.acquire(profile: 'p', version: '1');
      expect((await l.read())!.pid, pid);
    }, skip: Platform.isWindows);

    test('live foreign lock is respected and never killed', () async {
      final other = await Process.start('sleep', ['30']);
      addTearDown(() => other.kill());
      File('${tmp.path}/tiko.lock').writeAsStringSync(
        '{"pid": ${other.pid}, "port": 8787, "profile": "p", "version": "0", '
        '"started_at": "2026-01-01T00:00:00Z"}',
      );
      final l = RuntimeLock('${tmp.path}/tiko.lock');
      await expectLater(
        l.acquire(profile: 'p', version: '1'),
        throwsA(isA<LockHeldException>()),
      );
      expect(RuntimeLock.isAlive(other.pid), isTrue);
    }, skip: Platform.isWindows);
  });

  group('scheduler.duplicate_policy', () {
    test('default resend; nilai valid diterima', () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
''');
      expect(issues, isEmpty);
      expect(cfg.schedulerDuplicatePolicy, 'resend');

      final (review, reviewIssues) = TikoConfig.parse('''
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
scheduler:
  duplicate_policy: review
''');
      expect(reviewIssues, isEmpty);
      expect(review.schedulerDuplicatePolicy, 'review');
    });

    test('nilai tidak dikenal ditolak fail-closed', () {
      final (_, issues) = TikoConfig.parse('''
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
scheduler:
  duplicate_policy: haram
''');
      expect(issues, isNotEmpty);
      expect(
        issues.any((i) => i.path == 'scheduler.duplicate_policy'),
        isTrue,
      );
    });

    test('a2ui.open_url_allow di-parse sebagai daftar string', () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  default_chat: m
  chat:
    m:
      type: mock
a2ui:
  open_url_allow:
    - docs.example.com/docs
    - "*.example.com"
''');
      expect(issues, isEmpty);
      expect(cfg.a2uiOpenUrlAllow, [
        'docs.example.com/docs',
        '*.example.com',
      ]);
    });

    test('a2ui.open_url_allow menolak non-daftar', () {
      final (_, issues) = TikoConfig.parse('''
providers:
  default_chat: m
  chat:
    m:
      type: mock
a2ui:
  open_url_allow: "not a list"
''');
      expect(
        issues.any((i) => i.path == 'a2ui.open_url_allow'),
        isTrue,
      );
    });

    test('delta compaction default off, flag + cap bullet ter-parse', () {
      final (cfg, _) = TikoConfig.parse('''
providers:
  default_chat: m
  chat:
    m:
      type: mock
agent:
  delta_compaction: true
  delta_compaction_max_bullets: 48
''');
      expect(cfg.deltaCompaction, isTrue);
      expect(cfg.deltaCompactionMaxBullets, 48);

      final (def, _) = TikoConfig.parse('''
providers:
  default_chat: m
  chat:
    m:
      type: mock
''');
      expect(def.deltaCompaction, isFalse);
      expect(def.deltaCompactionMaxBullets, 96);

      final (clamped, _) = TikoConfig.parse('''
providers:
  default_chat: m
  chat:
    m:
      type: mock
agent:
  delta_compaction_max_bullets: 99999
''');
      expect(clamped.deltaCompactionMaxBullets, 96,
          reason: 'di luar 8..512 → fallback default 96');
    });

    test('fase 51 (S1–S3): interoception/subgoal_contract/self_model default on & bisa dimatikan', () {
      final (def, _) = TikoConfig.parse('''
providers:
  default_chat: m
  chat:
    m:
      type: mock
''');
      expect(def.agentInteroception, isTrue);
      expect(def.agentSubgoalContract, isTrue);
      expect(def.agentSelfModel, isTrue);

      final (off, _) = TikoConfig.parse('''
providers:
  default_chat: m
  chat:
    m:
      type: mock
agent:
  interoception: false
  subgoal_contract: false
  self_model: false
''');
      expect(off.agentInteroception, isFalse);
      expect(off.agentSubgoalContract, isFalse);
      expect(off.agentSelfModel, isFalse);
    });

    test('tool_maker auto + cache (fase 50): default dan custom', () {
      final (def, _) = TikoConfig.parse('''
providers:
  default_chat: m
  chat:
    m:
      type: mock
''');
      expect(def.toolMaker.autoEnabled, isFalse,
          reason: 'auto-trigger default off');
      expect(def.toolMaker.cacheEnabled, isTrue);
      expect(def.toolMaker.autoMissedThreshold, 3);

      final (cfg, _) = TikoConfig.parse('''
providers:
  default_chat: m
  chat:
    m:
      type: mock
tool_maker:
  auto_enabled: true
  auto_missed_threshold: 4
  auto_error_threshold: 6
  auto_cooldown_minutes: 30
  auto_max_per_day: 3
  cache_enabled: false
prompt_evolution:
  enabled: true
  repeats: 3
  max_tasks: 20
  min_improvement: 0.1
''');
      expect(cfg.toolMaker.autoEnabled, isTrue);
      expect(cfg.toolMaker.autoMissedThreshold, 4);
      expect(cfg.toolMaker.autoErrorThreshold, 6);
      expect(cfg.toolMaker.autoCooldownMinutes, 30);
      expect(cfg.toolMaker.autoMaxPerDay, 3);
      expect(cfg.toolMaker.cacheEnabled, isFalse);
      expect(cfg.promptEvolution.enabled, isTrue);
      expect(cfg.promptEvolution.repeats, 3);
      expect(cfg.promptEvolution.maxTasks, 20);
      expect(cfg.promptEvolution.minImprovement, 0.1);

      final (clamped, _) = TikoConfig.parse('''
providers:
  default_chat: m
  chat:
    m:
      type: mock
tool_maker:
  auto_missed_threshold: 999
prompt_evolution:
  repeats: 99
  min_improvement: 0.9
''');
      expect(clamped.toolMaker.autoMissedThreshold, 3);
      expect(clamped.promptEvolution.repeats, 2);
      expect(clamped.promptEvolution.minImprovement, 0.05);
    });

    test('nous_portal section parses bundling defaults dan SecretRef', () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  default_chat: m
  chat:
    m:
      type: mock
nous_portal:
  enabled: true
  base_url: "http://127.0.0.1:9/v1"
  client_id: tiko-test
  api_key: "env:NOUS_PORTAL_API_KEY"
  scopes:
    - models.read
    - tools.gateway
''');
      expect(issues, isEmpty);
      expect(cfg.nousPortalEnabled, isTrue);
      expect(cfg.nousPortalBaseUrl, 'http://127.0.0.1:9/v1');
      expect(cfg.nousPortalClientId, 'tiko-test');
      expect(cfg.nousPortalApiKeyRef, 'env:NOUS_PORTAL_API_KEY');
      expect(cfg.nousPortalScopes, ['models.read', 'tools.gateway']);
      // Endpoint device/token kosong -> diturunkan dari base_url saat login.
      expect(cfg.nousPortalDeviceAuthUrl, isEmpty);
      expect(cfg.nousPortalTokenUrl, isEmpty);
    });

    test('nous_portal default nonaktif dan api_key non-SecretRef ditolak', () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  default_chat: m
  chat:
    m:
      type: mock
''');
      expect(issues, isEmpty);
      expect(cfg.nousPortalEnabled, isFalse);
      expect(cfg.nousPortalBaseUrl, 'https://api.nousresearch.com');
      expect(cfg.nousPortalClientId, 'tiko-agent');
      expect(cfg.nousPortalApiKeyRef, isNull);

      final (bad, badIssues) = TikoConfig.parse('''
providers:
  default_chat: m
  chat:
    m:
      type: mock
nous_portal:
  api_key: "sk-rahasia-ditulis-langsung"
''');
      expect(bad.nousPortalApiKeyRef, isNull);
      expect(
        badIssues.any((i) => i.path == 'nous_portal.api_key'),
        isTrue,
        reason: 'secret mentah harus ditolak, wajib SecretRef env:',
      );
    });

    test('social default off tanpa section (docs/69)', () {
      final (cfg, issues) = TikoConfig.parse('''
providers:
  default_chat: local
  chat:
    local:
      type: openai_compat
      base_url: "http://127.0.0.1:11434/v1"
      model: m
''');
      expect(issues, isEmpty);
      expect(cfg.socialEnabled, isFalse);
      expect(cfg.socialPlatforms, isEmpty);
      expect(cfg.socialMarketplaceBrowser, isFalse);
      expect(cfg.socialMarketplaceAckTos, isFalse);
      expect(cfg.oauthSocial, isEmpty);
    });

    test('social section diparse (docs/69): enabled, dry_run, gate '
        'marketplace, platforms raw map', () {
      final (cfg, issues) = TikoConfig.parse('''
social:
  enabled: true
  dry_run: true
  marketplace_browser: true
  marketplace_ack_tos: true
  platforms:
    wordpress:
      enabled: true
      api_base: https://blog.example.com
      token: env:WP_APP_PASSWORD
      auth_scheme: basic
    x:
      enabled: true
      connection: social-x
''');
      expect(issues, isEmpty);
      expect(cfg.socialEnabled, isTrue);
      expect(cfg.socialDryRun, isTrue);
      expect(cfg.socialMarketplaceBrowser, isTrue);
      expect(cfg.socialMarketplaceAckTos, isTrue);
      expect(cfg.socialPlatforms.keys, containsAll(['wordpress', 'x']));
      expect((cfg.socialPlatforms['wordpress']!)['token'], 'env:WP_APP_PASSWORD');
    });

    test('oauth.social preset diparse sebagai raw map (docs/69)', () {
      final (cfg, issues) = TikoConfig.parse('''
oauth:
  social:
    x:
      client_id: env:TIKO_X_CLIENT
    linkedin:
      client_id: env:TIKO_LI_CLIENT
      client_secret: env:TIKO_LI_SECRET
''');
      expect(issues, isEmpty);
      expect(cfg.oauthSocial.keys, containsAll(['x', 'linkedin']));
      expect((cfg.oauthSocial['x']!)['client_id'], 'env:TIKO_X_CLIENT');
    });

    test('agent.memory_amem default off dan bisa diaktifkan (docs/70)', () {
      final (off, issuesOff) = TikoConfig.parse('''
providers:
  default_chat: local
  chat:
    local:
      type: openai_compat
      base_url: "http://127.0.0.1:11434/v1"
      model: m
''');
      expect(issuesOff, isEmpty);
      expect(off.agentMemoryAmem, isFalse);

      final (on, issuesOn) = TikoConfig.parse('''
agent:
  memory_amem: true
providers:
  default_chat: local
  chat:
    local:
      type: openai_compat
      base_url: "http://127.0.0.1:11434/v1"
      model: m
''');
      expect(issuesOn, isEmpty);
      expect(on.agentMemoryAmem, isTrue);
    });

    test('agent.memory_multihop default off dan bisa diaktifkan (docs/79)', () {
      final (off, issuesOff) = TikoConfig.parse('''
providers:
  default_chat: local
  chat:
    local:
      type: openai_compat
      base_url: "http://127.0.0.1:11434/v1"
      model: m
''');
      expect(issuesOff, isEmpty);
      expect(off.agentMemoryMultihop, isFalse);

      final (on, issuesOn) = TikoConfig.parse('''
agent:
  memory_multihop: true
providers:
  default_chat: local
  chat:
    local:
      type: openai_compat
      base_url: "http://127.0.0.1:11434/v1"
      model: m
''');
      expect(issuesOn, isEmpty);
      expect(on.agentMemoryMultihop, isTrue);
    });

    test('voice.stt default off dan bisa dikonfigurasi (docs/71)', () {
      final (off, issuesOff) = TikoConfig.parse('''
providers:
  default_chat: local
  chat:
    local:
      type: openai_compat
      base_url: "http://127.0.0.1:11434/v1"
      model: m
''');
      expect(issuesOff, isEmpty);
      expect(off.voice.sttProvider, isEmpty);
      expect(off.voice.sttBaseUrl, 'https://api.openai.com/v1');
      expect(off.voice.sttModel, 'whisper-1');

      final (on, issuesOn) = TikoConfig.parse('''
voice:
  stt_provider: openai
  stt_base_url: "https://api.example.com/v1"
  stt_api_key: env:TIKO_STT_KEY
  stt_model: whisper-large
providers:
  default_chat: local
  chat:
    local:
      type: openai_compat
      base_url: "http://127.0.0.1:11434/v1"
      model: m
''');
      expect(issuesOn, isEmpty);
      expect(on.voice.sttProvider, 'openai');
      expect(on.voice.sttBaseUrl, 'https://api.example.com/v1');
      expect(on.voice.sttApiKeyRef, 'env:TIKO_STT_KEY');
      expect(on.voice.sttModel, 'whisper-large');
    });

    test('meta + listing_draft default off dan bisa dikonfigurasi (docs/73)',
        () {
      final (off, issuesOff) = TikoConfig.parse('''
providers:
  default_chat: local
  chat:
    local:
      type: openai_compat
      base_url: "http://127.0.0.1:11434/v1"
      model: m
''');
      expect(issuesOff, isEmpty);
      expect(off.meta.catalogTokenRef, isEmpty);
      expect(off.meta.catalogBaseUrl, 'https://graph.facebook.com');
      expect(off.meta.catalogVersion, 'v23.0');
      expect(off.meta.catalogId, isEmpty);
      expect(off.agentListingDraft, isFalse);

      final (on, issuesOn) = TikoConfig.parse('''
meta:
  catalog_token: env:TIKO_META_TOKEN
  catalog_base_url: "https://graph.example.com"
  catalog_version: v22.0
  catalog_id: "CAT-1"
  merchant_settings_id: "MERCH-1"
agent:
  listing_draft: true
providers:
  default_chat: local
  chat:
    local:
      type: openai_compat
      base_url: "http://127.0.0.1:11434/v1"
      model: m
''');
      expect(issuesOn, isEmpty);
      expect(on.meta.catalogTokenRef, 'env:TIKO_META_TOKEN');
      expect(on.meta.catalogBaseUrl, 'https://graph.example.com');
      expect(on.meta.catalogVersion, 'v22.0');
      expect(on.meta.catalogId, 'CAT-1');
      expect(on.meta.merchantSettingsId, 'MERCH-1');
      expect(on.agentListingDraft, isTrue);
    });
  });
}
