import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// MCP config manager (GUI-P1) di atas fake agentd: GET/POST/DELETE
/// `/v1/mcp/config`, PATCH `/v1/mcp/config/<id>/enabled`, POST
/// `/v1/tools/enabled`.
void main() {
  late _ApiServer fake;
  late AgentApiClient client;
  late HttpAgentRepository repo;

  setUp(() async {
    fake = _ApiServer();
    client = AgentApiClient(baseUrl: await fake.start(), token: 't');
    repo = HttpAgentRepository(client);
  });

  tearDown(() async {
    client.close();
    await fake.close();
  });

  test('mcpConfig() mengembalikan snapshot typed', () async {
    final snap = await repo.mcpConfig();
    expect(snap.servers.length, 1);
    expect(snap.servers.single.id, 'local-tools');
    expect(snap.servers.single.type, 'stdio');
    expect(snap.servers.single.command, 'npx');
    expect(snap.servers.single.allow, ['read_file']);
    expect(snap.servers.single.enabled, isTrue);
    expect(snap.maxServers, 8);
    expect(snap.restartRequired, isTrue);
  });

  test('upsertMcpServer() POST body utuh', () async {
    final result = await repo.upsertMcpServer({
      'id': 'remote',
      'type': 'http',
      'url': 'https://mcp.example.com',
      'allow': ['search'],
      'headers': {'Authorization': 'Bearer ghp_x'},
    });
    expect(result['ok'], isTrue);
    expect(fake.lastUpsertBody['id'], 'remote');
    expect(fake.lastUpsertBody['headers']['Authorization'], 'Bearer ghp_x');
    expect(fake.lastUpsertPath, '/v1/mcp/config');
  });

  test('deleteMcpServer() DELETE path dengan id', () async {
    final result = await repo.deleteMcpServer('local-tools');
    expect(result['ok'], isTrue);
    expect(fake.lastDeletePath, '/v1/mcp/config/local-tools');
  });

  test('setMcpServerEnabled() PATCH body enabled bool', () async {
    final result = await repo.setMcpServerEnabled('local-tools', false);
    expect(result['ok'], isTrue);
    expect(fake.lastTogglePath, '/v1/mcp/config/local-tools/enabled');
    expect(fake.lastToggleBody, {'enabled': false});
  });

  test('setToolEnabled() POST body tool + enabled', () async {
    final result = await repo.setToolEnabled('shell', false);
    expect(result['ok'], isTrue);
    expect(fake.lastToolTogglePath, '/v1/tools/enabled');
    expect(fake.lastToolToggleBody, {'tool': 'shell', 'enabled': false});
  });
}

class _ApiServer {
  HttpServer? _server;
  Map<String, dynamic> lastUpsertBody = {};
  String lastUpsertPath = '';
  String lastDeletePath = '';
  String lastTogglePath = '';
  Map<String, dynamic> lastToggleBody = {};
  String lastToolTogglePath = '';
  Map<String, dynamic> lastToolToggleBody = {};

  Future<String> start() async {
    _server = await HttpServer.bind('127.0.0.1', 0);
    unawaited(_serve());
    return 'http://127.0.0.1:${_server!.port}';
  }

  Future<void> _serve() async {
    final server = _server!;
    await for (final req in server) {
      final path = req.uri.path;
      final body = await utf8.decoder.bind(req).join();
      if (req.method == 'GET' && path == '/v1/mcp/config') {
        _json(req, {
          'config_path': '/cfg/agent.yaml',
          'restart_required': true,
          'max_servers': 8,
          'servers': [
            {
              'id': 'local-tools',
              'type': 'stdio',
              'command': 'npx',
              'args': ['-y', 'server-x'],
              'allow': ['read_file'],
              'risk': 'high',
              'enabled': true,
            },
          ],
        });
      } else if (req.method == 'POST' && path == '/v1/mcp/config') {
        lastUpsertPath = path;
        lastUpsertBody =
            Map<String, dynamic>.from(jsonDecode(body) as Map);
        _json(req, {'ok': true, 'id': lastUpsertBody['id'], 'revision': 2});
      } else if (req.method == 'DELETE' && path.startsWith('/v1/mcp/config/')) {
        lastDeletePath = path;
        _json(req, {'ok': true});
      } else if (req.method == 'PATCH' && path.endsWith('/enabled')) {
        lastTogglePath = path;
        lastToggleBody =
            Map<String, dynamic>.from(jsonDecode(body) as Map);
        _json(req, {'ok': true});
      } else if (req.method == 'POST' && path == '/v1/tools/enabled') {
        lastToolTogglePath = path;
        lastToolToggleBody =
            Map<String, dynamic>.from(jsonDecode(body) as Map);
        _json(req, {'ok': true, 'disabled': false});
      } else {
        _json(req, {'ok': false}, status: 404);
      }
    }
  }

  void _json(HttpRequest req, Map<String, dynamic> body, {int status = 200}) {
    req.response.statusCode = status;
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode(body));
    req.response.close();
  }

  Future<void> close() async {
    await _server?.close(force: true);
  }
}
