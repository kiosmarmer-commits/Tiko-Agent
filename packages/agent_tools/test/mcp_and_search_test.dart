import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  test('web_search tool registered', () {
    final reg = ToolRegistry();
    reg.registerAll(createBuiltinTools(workspaceRoot: '.'));
    expect(reg.names, contains('web_search'));
  });

  test('web_search fails gracefully without SearXNG', () async {
    final tool = WebSearchTool(
      searxngBaseUrl: 'http://127.0.0.1:9',
      ddgsEnabled: false, // Disable DDGS to test SearXNG-only behavior
      ddgHtmlEnabled: false,
      ddgLiteEnabled: false,
      wikipediaEnabled: false,
      openalexEnabled: false,
      arxivEnabled: false,
    );
    final session = Session(id: 's', channel: 'cli', userKey: 'u');
    final r = await tool.run({
      'query': 'test',
    }, ToolContext(session: session, workspacePath: '.'));
    expect(r.isError, isTrue);
  });

  test('MCP loader requires an explicit non-empty allowlist', () async {
    final registry = ToolRegistry();
    final loader = McpToolLoader(registry, sandbox: SandboxRunner());
    final loaded = await loader.loadServers([
      {
        'id': 'unrestricted',
        'command': 'python3',
        'args': ['-V'],
        'allow': [],
      },
    ]);
    expect(loaded, 0);
    expect(registry.names, isEmpty);
    expect(loader.statuses.single['status'], 'disabled');
  });

  test('MCP HTTP loader rejects unsafe custom header values', () async {
    final registry = ToolRegistry();
    final loader = McpToolLoader(registry, sandbox: SandboxRunner());
    final loaded = await loader.loadServers([
      {
        'id': 'remote',
        'type': 'http',
        'url': 'https://mcp.example.test/mcp',
        'headers': {'Authorization': 'Bearer secret\r\nX-Injected: yes'},
        'allow': ['ping'],
        'risk': 'high',
      },
    ]);
    expect(loaded, 0);
    expect(loader.statuses.single['status'], 'invalid');
    expect(registry.names, isEmpty);
  });

  test(
    'MCP HTTP loader menerima oauth authorization_code bentuk emission tool_ops',
    () async {
      final registry = ToolRegistry();
      final loader = McpToolLoader(registry, sandbox: SandboxRunner());
      final loaded = await loader.loadServers([
        {
          'id': 'gmail',
          'type': 'http',
          'url': 'https://gmailmcp.example.test/mcp/v1',
          'allow': ['send_email'],
          'risk': 'high',
          'oauth': {
            'grant_type': 'authorization_code',
            'server_url': 'https://gmailmcp.example.test/mcp/v1',
            'client_id': 'tiko-agent.apps.googleusercontent.com',
            'client_secret': 'GOCSPX-secret',
            'scopes': ['https://mail.google.com/'],
            'redirect_port': 0,
            'auth_method': 'post',
            'use_discovery': true,
            'use_pkce': true,
            'token_store': '${Directory.systemTemp.path}/mcp_oauth_gmail.json',
          },
        },
      ]);
      expect(loaded, 0);
      expect(
        loader.statuses.single['status'],
        'failed',
        reason:
            'oauth valid; kegagalan hanya karena host tidak terjangkau: '
            '${loader.statuses.single['detail']}',
      );
    },
  );

  test(
    'MCP HTTP loader menolak oauth authorization_code tidak valid',
    () async {
      final registry = ToolRegistry();
      final loader = McpToolLoader(registry, sandbox: SandboxRunner());
      await loader.loadServers([
        {
          'id': 'bad',
          'type': 'http',
          'url': 'https://mcp.example.test/mcp',
          'allow': ['t'],
          'risk': 'high',
          'oauth': {
            'grant_type': 'authorization_code',
            'server_url': 'https://mcp.example.test/mcp',
            'redirect_port': 70000,
          },
        },
      ]);
      expect(loader.statuses.single['status'], 'invalid');
      expect('${loader.statuses.single['detail']}', contains('redirect_port'));
    },
  );

  test('MCP client refuses host execution without an OS sandbox', () async {
    final client = StdioMcpClient(command: 'python3', args: ['-V']);
    await expectLater(client.start(), throwsUnsupportedError);
    await client.close();
  });

  test(
    'MCP stdio mock server tools/list and tools/call',
    () async {
      final serverPath =
          [
            'tools/mock_mcp_server/server.py',
            '../../tools/mock_mcp_server/server.py',
            '../../../tools/mock_mcp_server/server.py',
          ].firstWhere(
            (p) => File(p).existsSync(),
            orElse: () => 'tools/mock_mcp_server/server.py',
          );
      if (!File(serverPath).existsSync()) {
        // Skip if path not found from test cwd
        return;
      }
      final client = StdioMcpClient(
        command: 'python3',
        args: [serverPath],
        allowUnsandboxedForTesting: true,
      );
      try {
        await client.start();
        final tools = await client.listTools();
        client.allowedTools = tools.map((tool) => tool.name).toSet();
        expect(tools.map((t) => t.name), containsAll(['ping', 'echo']));
        final pong = await client.callTool('ping', {});
        expect(pong, contains('pong'));
        expect(pong, contains('untrusted_data'));
        final echo = await client.callTool('echo', {'text': 'halo'});
        expect(echo, contains('halo'));
      } finally {
        await client.close();
      }
    },
    timeout: const Timeout(Duration(seconds: 15)),
  );

  test(
    'MCP stdio negotiates stateless 2026 protocol and uses per-request metadata',
    () async {
      final serverPath =
          [
            'tools/mock_mcp_server/server.py',
            '../../tools/mock_mcp_server/server.py',
            '../../../tools/mock_mcp_server/server.py',
          ].firstWhere(
            (p) => File(p).existsSync(),
            orElse: () => 'tools/mock_mcp_server/server.py',
          );
      if (!File(serverPath).existsSync()) return;
      final client = StdioMcpClient(
        command: 'python3',
        args: [serverPath, '--modern'],
        allowUnsandboxedForTesting: true,
      );
      try {
        await client.start();
        expect(client.serverName, 'modern-mock');
        final tools = await client.listTools();
        expect(tools.map((tool) => tool.name), containsAll(['ping', 'echo']));
        client.allowedTools = tools.map((tool) => tool.name).toSet();
        expect(
          await client.callTool('echo', {'text': 'modern'}),
          contains('modern'),
        );
      } finally {
        await client.close();
      }
    },
    timeout: const Timeout(Duration(seconds: 15)),
  );
}
