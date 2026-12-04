import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

class _NoopSsrf extends SsrfGuard {
  @override
  Future<String?> checkUrl(String url) async => null;
}

/// Guard tiruan yang hanya mengizinkan satu URL persis — untuk menguji
/// jalur fail-closed tanpa jaringan nyata.
class _AllowExactSsrf extends SsrfGuard {
  _AllowExactSsrf(this.allowedUrl);

  final String allowedUrl;

  @override
  Future<String?> checkUrl(String url) async =>
      url == allowedUrl ? null : 'Host diblokir (test)';
}

/// Registry tiruan di loopback untuk menguji klien tanpa jaringan nyata.
Future<HttpServer> _startRegistry(Map<String, dynamic> Function(HttpRequest) route) async {
  final server = await HttpServer.bind('127.0.0.1', 0);
  server.listen((request) async {
    final payload = route(request);
    final response = request.response;
    if (payload['redirect'] == true) {
      await response.redirect(Uri.parse('http://127.0.0.1:1/'));
      return;
    }
    response.statusCode = (payload['status'] as int?) ?? 200;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(payload['body'] ?? {}));
    await response.close();
  });
  return server;
}

void main() {
  group('McpRegistryClient', () {
    test('base URL non-https ditolak (fail-closed)', () async {
      final client = McpRegistryClient(baseUrl: 'http://registry.example.com');
      final result = await client.search('file');
      expect(result.ok, isFalse);
      expect(result.error, contains('https'));
    });

    test('search mem-parse daftar server bentuk {servers: [{server: ...}]}',
        () async {
      final server = await _startRegistry((request) {
        expect(request.uri.path, '/v0/servers');
        expect(request.uri.queryParameters['search'], 'github');
        return {
          'body': {
            'servers': [
              {
                'server': {
                  'name': 'io.github.user/github-mcp',
                  'description': 'GitHub tools',
                  'version': '1.2.3',
                  'repository': {'url': 'https://github.com/user/github-mcp'},
                  'packages': [
                    {
                      'registryType': 'npm',
                      'identifier': '@user/github-mcp',
                      'version': '1.2.3',
                    },
                  ],
                },
              },
              {'server': {'description': 'tanpa nama — dilewati'}},
            ],
          },
        };
      });
      addTearDown(server.close);

      final client = McpRegistryClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        allowInsecureBase: true,
      );
      final result = await client.search('github');
      expect(result.ok, isTrue);
      expect(result.servers, hasLength(1));
      final s = result.servers.single;
      expect(s.name, 'io.github.user/github-mcp');
      expect(s.version, '1.2.3');
      expect(s.repositoryUrl, 'https://github.com/user/github-mcp');
      expect(s.packages.single['registry_type'], 'npm');
    });

    test('get 404 dianggap kosong, redirect ditolak', () async {
      var calls = 0;
      final server = await _startRegistry((request) {
        calls++;
        if (calls == 1) {
          return {'status': 404, 'body': {}};
        }
        return {'redirect': true, 'body': {}};
      });
      addTearDown(server.close);

      final client = McpRegistryClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        allowInsecureBase: true,
      );
      final empty = await client.get('io.github.user/tidak-ada');
      expect(empty.ok, isTrue);
      expect(empty.servers, isEmpty);

      final redirected = await client.get('io.github.user/lain');
      expect(redirected.ok, isFalse);
      expect(redirected.error, contains('redirect'));
    });
  });

  group('McpRegistrySearchTool', () {
    test('query kosong ditolak; hasil dikembalikan JSON', () async {
      final tool = McpRegistrySearchTool();
      final empty = await tool.run({'query': ''}, _ctx);
      expect(empty.isError, isTrue);

      final server = await _startRegistry((request) {
        return {
          'body': {
            'servers': [
              {'server': {'name': 'io.github.user/fs', 'description': 'filesystem'}}
            ],
          },
        };
      });
      addTearDown(server.close);
      final client = McpRegistryClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        allowInsecureBase: true,
      );
      final ok = await McpRegistrySearchTool(client: client).run(
        {'query': 'fs', 'limit': 5},
        _ctx,
      );
      expect(ok.isError, isFalse);
      expect(ok.content, contains('io.github.user/fs'));
    });
  });

  group('McpRegistryPreviewTool', () {
    test('paket npm → snippet stdio npx dengan id tersanitasi', () async {
      final server = await _startRegistry((request) {
        expect(request.uri.path, '/v0/servers/io.github.user%2Fgithub-mcp');
        return {
          'body': {
            'server': {
              'name': 'io.github.user/github-mcp',
              'description': 'GitHub tools',
              'version': '1.2.3',
              'packages': [
                {
                  'registryType': 'npm',
                  'identifier': '@user/github-mcp',
                  'version': '1.2.3',
                },
              ],
            },
          },
        };
      });
      addTearDown(server.close);
      final client = McpRegistryClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        allowInsecureBase: true,
      );
      final tool = McpRegistryPreviewTool(client: client);
      final result = await tool.run({
        'name': 'io.github.user/github-mcp',
        'allow': ['search_repositories', 'create_issue'],
      }, _ctx);
      expect(result.isError, isFalse);
      final payload = jsonDecode(result.content) as Map<String, dynamic>;
      expect(payload['config_id'], 'io_github_user_github-mcp');
      final snippet = payload['snippet'] as String;
      expect(snippet, contains("id: 'io_github_user_github-mcp'"));
      expect(snippet, contains('type: stdio'));
      expect(snippet, contains("command: 'npx'"));
      expect(snippet, contains("'@user/github-mcp@1.2.3'"));
      expect(snippet, contains("- 'search_repositories'"));
      expect(snippet, contains('risk: medium'));
      final catatan = (payload['catatan'] as List).join(' ');
      expect(catatan, contains('tidak menulis config'));
    });

    test('remote https tanpa paket → snippet type http url', () async {
      final server = await _startRegistry((request) {
        return {
          'body': {
            'server': {
              'name': 'io.github.user/remote-svc',
              'description': 'Remote MCP',
              'version': '2.0.0',
              'remotes': [
                {'type': 'http', 'url': 'https://mcp.example.com/sse'},
              ],
            },
          },
        };
      });
      addTearDown(server.close);
      final client = McpRegistryClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        allowInsecureBase: true,
      );
      final tool = McpRegistryPreviewTool(client: client);
      final result = await tool.run({
        'name': 'io.github.user/remote-svc',
        'allow': ['tool_x'],
        'risk': 'high',
        'enabled': false,
      }, _ctx);
      expect(result.isError, isFalse);
      final snippet =
          (jsonDecode(result.content) as Map<String, dynamic>)['snippet']
              as String;
      expect(snippet, contains('type: http'));
      expect(snippet, contains("url: 'https://mcp.example.com/sse'"));
      expect(snippet, contains('risk: high'));
      expect(snippet, contains('enabled: false'));
    });

    test('fail-closed: allow kosong, risk salah, server tidak ada, tanpa paket',
        () async {
      final server = await _startRegistry((request) {
        if (request.uri.path.contains('tidak-ada')) {
          return {'status': 404, 'body': {}};
        }
        return {
          'body': {
            'server': {
              'name': 'io.github.user/tanpa-paket',
              'description': 'tidak ada packages/remotes',
              'version': '0.1.0',
            },
          },
        };
      });
      addTearDown(server.close);
      final client = McpRegistryClient(
        baseUrl: 'http://127.0.0.1:${server.port}',
        allowInsecureBase: true,
      );
      final tool = McpRegistryPreviewTool(client: client);

      final noAllow = await tool.run({'name': 'io.github.user/x'}, _ctx);
      expect(noAllow.isError, isTrue);
      expect(noAllow.content, contains('allow wajib non-empty'));

      final badRisk = await tool.run({
        'name': 'io.github.user/x',
        'allow': ['t'],
        'risk': 'low',
      }, _ctx);
      expect(badRisk.isError, isTrue);
      expect(badRisk.content, contains("risk harus 'medium'"));

      final notFound = await tool.run(
        {'name': 'io.github.user/tidak-ada', 'allow': ['t']},
        _ctx,
      );
      expect(notFound.isError, isTrue);
      expect(notFound.content, contains('tidak ditemukan'));

      final noPackages = await tool.run(
        {'name': 'io.github.user/tanpa-paket', 'allow': ['t']},
        _ctx,
      );
      expect(noPackages.isError, isTrue);
      expect(noPackages.content, contains('packages'));
    });
  });

  group('A2aHttpServer', () {
    test('agent card + message/send + tasks/get end-to-end', () async {
      final server = A2aHttpServer(
        handler: (text, {String? taskId}) async => 'BALASAN: $text',
        port: 0,
      );
      await server.serve();
      addTearDown(server.close);
      final base = 'http://127.0.0.1:${server.boundPort}';

      final cardResp = await HttpClient()
          .getUrl(Uri.parse('$base/.well-known/agent-card.json'))
          .then((req) => req.close());
      final card = jsonDecode(await utf8.decoder.bind(cardResp).join())
          as Map<String, dynamic>;
      expect(card['name'], 'tiko-agent');
      expect(card['protocolVersion'], '1.0');
      expect((card['capabilities'] as Map)['streaming'], isTrue);
      expect((card['capabilities'] as Map)['pushNotifications'], isTrue);

      final sendResp = await _post(base, {
        'jsonrpc': '2.0',
        'id': 'r1',
        'method': 'message/send',
        'params': {
          'message': {
            'role': 'user',
            'kind': 'message',
            'messageId': 'm1',
            'parts': [
              {'kind': 'text', 'text': 'ringkas repo ini'},
            ],
          },
        },
      });
      final send = jsonDecode(sendResp) as Map<String, dynamic>;
      final task = send['result'] as Map<String, dynamic>;
      final taskId = task['id'] as String;
      expect((task['status'] as Map)['state'], 'completed');
      final parts = ((task['artifacts'] as List).first as Map)['parts'] as List;
      expect((parts.first as Map)['text'], 'BALASAN: ringkas repo ini');

      final getResp = await _post(base, {
        'jsonrpc': '2.0',
        'id': 'r2',
        'method': 'tasks/get',
        'params': {'id': taskId},
      });
      final got = jsonDecode(getResp) as Map<String, dynamic>;
      expect(((got['result'] as Map)['status'] as Map)['state'], 'completed');
    });

    test('message kosong -32602, method tak dikenal -32601, body rusak -32700',
        () async {
      final server = A2aHttpServer(handler: (text, {String? taskId}) async => text);
      await server.serve();
      addTearDown(server.close);
      final base = 'http://127.0.0.1:${server.boundPort}';

      final empty = jsonDecode(await _post(base, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'message/send',
        'params': {
          'message': {
            'parts': [
              {'kind': 'text', 'text': '   '},
            ],
          },
        },
      })) as Map<String, dynamic>;
      expect((empty['error'] as Map)['code'], -32602);

      final unknown = jsonDecode(await _post(base, {
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'metode/tidak-ada',
        'params': {},
      })) as Map<String, dynamic>;
      expect((unknown['error'] as Map)['code'], -32601);

      final raw = await HttpClient()
          .postUrl(Uri.parse(base))
          .then((req) async {
        req.headers.contentType = ContentType.json;
        req.write('{bukan json');
        return req.close();
      });
      final bad = jsonDecode(await utf8.decoder.bind(raw).join())
          as Map<String, dynamic>;
      expect((bad['error'] as Map)['code'], -32700);
    });

    test('auth bearer token wajib bila diisi', () async {
      final server = A2aHttpServer(
        handler: (text, {String? taskId}) async => text,
        authToken: 'rahasia',
      );
      await server.serve();
      addTearDown(server.close);
      final base = 'http://127.0.0.1:${server.boundPort}';

      final card = await HttpClient()
          .getUrl(Uri.parse('$base/.well-known/agent-card.json'))
          .then((req) => req.close());
      expect(card.statusCode, 401);
    });

    test('message/stream SSE: urutan event submitted→working→artifact→completed',
        () async {
      final server = A2aHttpServer(
        handler: (text, {String? taskId}) async => 'HASIL: $text',
        port: 0,
      );
      await server.serve();
      addTearDown(server.close);
      final base = 'http://127.0.0.1:${server.boundPort}';

      final response = await HttpClient()
          .postUrl(Uri.parse(base))
          .then((req) async {
        req.headers.contentType = ContentType.json;
        req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
        req.write(jsonEncode({
          'jsonrpc': '2.0',
          'id': 's1',
          'method': 'message/stream',
          'params': {
            'message': {
              'role': 'user',
              'kind': 'message',
              'messageId': 'm-s1',
              'parts': [
                {'kind': 'text', 'text': 'halo stream'},
              ],
            },
          },
        }));
        return req.close();
      });
      expect(
        response.headers.contentType.toString(),
        contains('text/event-stream'),
      );
      final body = await utf8.decoder.bind(response).join();
      final events = body
          .split('\n\n')
          .where((chunk) => chunk.startsWith('data: '))
          .map((chunk) =>
              jsonDecode(chunk.substring('data: '.length)) as Map<String, dynamic>)
          .toList();
      expect(events, hasLength(4));
      for (final event in events) {
        expect(event['jsonrpc'], '2.0');
        expect(event['id'], 's1');
      }
      expect(events[0]['result']['status']['state'], 'submitted');
      expect(events[1]['result']['status']['state'], 'working');
      expect(events[2]['result']['kind'], 'artifact-update');
      expect(
        (events[2]['result']['artifact']['parts'] as List).first['text'],
        'HASIL: halo stream',
      );
      expect(events[3]['result']['status']['state'], 'completed');
      expect(
        events[3]['result'].containsKey('final'),
        isFalse,
        reason: 'A2A v1.0 menghapus field final dari TaskStatusUpdateEvent',
      );

      final getResp = await _post(base, {
        'jsonrpc': '2.0',
        'id': 's2',
        'method': 'tasks/get',
        'params': {'id': events[0]['result']['taskId']},
      });
      final got = jsonDecode(getResp) as Map<String, dynamic>;
      expect(((got['result'] as Map)['status'] as Map)['state'], 'completed');
    });

    test('message/stream handler gagal → event final failed', () async {
      final server = A2aHttpServer(
        handler: (text, {String? taskId}) async => throw StateError('boom'),
      );
      await server.serve();
      addTearDown(server.close);
      final base = 'http://127.0.0.1:${server.boundPort}';

      final response = await HttpClient()
          .postUrl(Uri.parse(base))
          .then((req) async {
        req.headers.contentType = ContentType.json;
        req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
        req.write(jsonEncode({
          'jsonrpc': '2.0',
          'id': 'f1',
          'method': 'message/stream',
          'params': {
            'message': {
              'parts': [
                {'kind': 'text', 'text': 'x'},
              ],
            },
          },
        }));
        return req.close();
      });
      final body = await utf8.decoder.bind(response).join();
      final events = body
          .split('\n\n')
          .where((chunk) => chunk.startsWith('data: '))
          .map((chunk) =>
              jsonDecode(chunk.substring('data: '.length)) as Map<String, dynamic>)
          .toList();
      expect(events.last['result']['status']['state'], 'failed');
      expect(
        events.last['result'].containsKey('final'),
        isFalse,
        reason: 'A2A v1.0 menghapus field final dari TaskStatusUpdateEvent',
      );
      expect(
        events.where((e) => e['result']['kind'] == 'artifact-update'),
        isEmpty,
        reason: 'task gagal tidak memancarkan artifact',
      );
    });

    test('message/stream tanpa Accept SSE ditolak -32602 (fail-closed)',
        () async {
      final server = A2aHttpServer(
        handler: (text, {String? taskId}) async => text,
      );
      await server.serve();
      addTearDown(server.close);
      final base = 'http://127.0.0.1:${server.boundPort}';

      final resp = jsonDecode(await _post(base, {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'message/stream',
        'params': {
          'message': {
            'parts': [
              {'kind': 'text', 'text': 'halo'},
            ],
          },
        },
      })) as Map<String, dynamic>;
      expect((resp['error'] as Map)['code'], -32602);
      expect((resp['error'] as Map)['message'], contains('text/event-stream'));
    });

    test('push notification: callback POST {taskId, state, text} terkirim',
        () async {
      final received = <Map<String, dynamic>>[];
      final receiver = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(receiver.close);
      receiver.listen((request) async {
        received.add(
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>,
        );
        request.response.statusCode = 200;
        await request.response.close();
      });

      final server = A2aHttpServer(
        handler: (text, {String? taskId}) async => 'PUSH-OK',
        ssrf: _NoopSsrf(),
      );
      await server.serve();
      addTearDown(server.close);
      final base = 'http://127.0.0.1:${server.boundPort}';

      await _post(base, {
        'jsonrpc': '2.0',
        'id': 'p1',
        'method': 'message/send',
        'params': {
          'message': {
            'parts': [
              {'kind': 'text', 'text': 'tolong'},
            ],
          },
          'configuration': {
            'pushNotification': {
              'url': 'http://127.0.0.1:${receiver.port}/callback',
              'token': 'tok-rahasia',
            },
          },
        },
      });

      Map<String, dynamic>? push;
      for (var i = 0; i < 50 && push == null; i++) {
        if (received.isNotEmpty) {
          push = received.first;
        } else {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }
      expect(push, isNotNull);
      expect(push!['state'], 'completed');
      expect(push['text'], 'PUSH-OK');
      expect(push['taskId'], isNotEmpty);
    });

    test('push ke URL yang diblokir SSRF tidak menggagalkan task', () async {
      final server = A2aHttpServer(
        handler: (text, {String? taskId}) async => 'aman',
      );
      await server.serve();
      addTearDown(server.close);
      final base = 'http://127.0.0.1:${server.boundPort}';

      final resp = jsonDecode(await _post(base, {
        'jsonrpc': '2.0',
        'id': 'p2',
        'method': 'message/send',
        'params': {
          'message': {
            'parts': [
              {'kind': 'text', 'text': 'tolong'},
            ],
          },
          'configuration': {
            'pushNotification': {'url': 'http://127.0.0.1:9/callback'},
          },
        },
      })) as Map<String, dynamic>;
      final task = resp['result'] as Map<String, dynamic>;
      expect((task['status'] as Map)['state'], 'completed');

      final getResp = await _post(base, {
        'jsonrpc': '2.0',
        'id': 'p3',
        'method': 'tasks/get',
        'params': {'id': task['id']},
      });
      final got = jsonDecode(getResp) as Map<String, dynamic>;
      expect((got['result'] as Map)['push'], contains('blocked'));
    });
  });

  group('A2aSendTaskTool (push params)', () {
    test('push_url/push_token diteruskan sebagai configuration.pushNotification',
        () async {
      Map<String, dynamic>? captured;
      final target = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(target.close);
      target.listen((request) async {
        captured =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({
          'jsonrpc': '2.0',
          'id': 'x',
          'result': {
            'id': 't-1',
            'kind': 'task',
            'status': {'state': 'completed'},
            'artifacts': [
              {
                'parts': [
                  {'kind': 'text', 'text': 'siap'},
                ],
              },
            ],
          },
        }));
        await request.response.close();
      });

      final tool = A2aSendTaskTool(ssrf: _NoopSsrf());
      final result = await tool.run({
        'url': 'http://127.0.0.1:${target.port}',
        'message': 'halo',
        'push_url': 'http://cb.example/callback',
        'push_token': 'tok-rahasia',
      }, _ctx);
      expect(result.isError, isFalse);
      expect(captured, isNotNull);
      final params = captured!['params'] as Map<String, dynamic>;
      final push =
          (params['configuration'] as Map)['pushNotification'] as Map;
      expect(push['url'], 'http://cb.example/callback');
      expect(push['token'], 'tok-rahasia');
    });

    test('push_url diblokir SSRF → error fail-closed', () async {
      final mainUrl = 'https://peer.example.com/a2a';
      final tool = A2aSendTaskTool(
        ssrf: _AllowExactSsrf(mainUrl),
      );
      final result = await tool.run({
        'url': mainUrl,
        'message': 'halo',
        'push_url': 'http://127.0.0.1:9/callback',
      }, _ctx);
      expect(result.isError, isTrue);
      expect(result.content, contains('push_url ditolak'));
    });
  });

  group('A2aAgentCardTool', () {
    test('ambil dan ringkas agent card dari agen tiruan', () async {
      final server = A2aHttpServer(
        handler: (text, {String? taskId}) async => text,
        agentName: 'peer-agent',
      );
      await server.serve();
      addTearDown(server.close);

      final tool = A2aAgentCardTool(ssrf: _NoopSsrf());
      final result = await tool.run(
        {'url': 'http://127.0.0.1:${server.boundPort}'},
        _ctx,
      );
      expect(result.isError, isFalse);
      final summary = jsonDecode(result.content) as Map<String, dynamic>;
      expect(summary['name'], 'peer-agent');
      expect(summary['protocol_version'], '1.0');
    });
  });

  group('SubagentBackground (subagent_bg + subagent_collect)', () {
    setUp(() {
      SubagentBackgroundStore.clear();
    });

    test('spawn → running → collect menghasilkan output', () async {
      final spawn = SubagentBackgroundSpawnTool(
        runner: ({
          required goal,
          required context,
          required parent,
          required depth,
          required budget,
          required allowedTools,
        }) async {
          await Future<void>.delayed(const Duration(milliseconds: 120));
          return const SubagentResult(success: true, output: 'hasil-bg', tokenCount: 10);
        },
      );
      final spawned = await spawn.run({'goal': 'riset'}, _ctx);
      expect(spawned.isError, isFalse);
      final id =
          (jsonDecode(spawned.content) as Map<String, dynamic>)['subagent_id']
              as String;

      const collect = SubagentCollectTool();
      final done = await collect.run({'subagent_id': id, 'wait_sec': 5}, _ctx);
      expect(done.isError, isFalse);
      final payload = jsonDecode(done.content) as Map<String, dynamic>;
      expect(payload['state'], 'done');
      expect((payload['result'] as Map)['output'], 'hasil-bg');
    });

    test('runner gagal → collect melaporkan failed', () async {
      final spawn = SubagentBackgroundSpawnTool(
        runner: ({
          required goal,
          required context,
          required parent,
          required depth,
          required budget,
          required allowedTools,
        }) async => throw StateError('boom'),
      );
      final spawned = await spawn.run({'goal': 'riset'}, _ctx);
      final id =
          (jsonDecode(spawned.content) as Map<String, dynamic>)['subagent_id']
              as String;
      final done = await const SubagentCollectTool().run(
        {'subagent_id': id, 'wait_sec': 2},
        _ctx,
      );
      expect(done.isError, isTrue);
      expect(done.content, contains('failed'));
    });

    test('goal kosong ditolak; tanpa runner ditolak; listing kosong', () async {
      final noRunner = SubagentBackgroundSpawnTool();
      final empty = await noRunner.run({'goal': ''}, _ctx);
      expect(empty.isError, isTrue);

      final spawned = await noRunner.run({'goal': 'x'}, _ctx);
      expect(spawned.isError, isTrue);
      expect(spawned.content, contains('runner'));

      final listing = await const SubagentCollectTool().run({}, _ctx);
      expect(listing.content, contains('"tasks"'));
    });
  });

  group('SqlGuardTool', () {
    test('SELECT/WITH read-only diterima, DML/DDL ditolak', () {
      expect(
        SqlGuardTool.validate('SELECT id, name FROM users WHERE id = 1')
            .ok,
        isTrue,
      );
      expect(
        SqlGuardTool.validate('WITH t AS (SELECT 1) SELECT * FROM t').ok,
        isTrue,
      );
      expect(
        SqlGuardTool.validate('DROP TABLE users').ok,
        isFalse,
      );
      expect(
        SqlGuardTool.validate("SELECT 'delete' FROM t").ok,
        isFalse,
        reason: 'keyword di dalam string pun ditangkap (bias fail-closed)',
      );
      expect(
        SqlGuardTool.validate('SELECT 1; SELECT 2').ok,
        isFalse,
      );
      expect(
        SqlGuardTool.validate('SELECT /* hidden */ 1').ok,
        isFalse,
      );
      expect(
        SqlGuardTool.validate('SELECT id INTO tmp FROM users').ok,
        isFalse,
      );
      expect(
        SqlGuardTool.validate('SELECT * FROM t LIMIT 10', requireLimit: true).ok,
        isTrue,
      );
      expect(
        SqlGuardTool.validate('SELECT * FROM t', requireLimit: true).ok,
        isFalse,
      );
    });

    test('tool run mengembalikan JSON verdict', () async {
      const tool = SqlGuardTool();
      final ok = await tool.run({'sql': 'SELECT 1'}, _ctx);
      expect(ok.isError, isFalse);
      final bad = await tool.run({'sql': 'DELETE FROM users'}, _ctx);
      expect(bad.isError, isTrue);
      expect(bad.content, contains('delete'));
    });
  });

  group('PaperMetadataTool', () {
    test('ekstrak DOI, arXiv, tahun, venue, bibtex, judul', () {
      const text = '''
Title: Attention Isolation
Published 2024 in NeurIPS. DOI: 10.1234/abc.def.567 Preprint arXiv:2412.01234v2
@inproceedings{foo2024,
  title = {Attention Isolation},
  year = {2024},
}
''';
      final meta = PaperMetadataTool.extract(text);
      expect(meta['doi'], '10.1234/abc.def.567');
      expect(meta['arxiv_id'], '2412.01234');
      expect(meta['year'], 2024);
      expect(meta['venue_candidates'], contains('NeurIPS'));
      expect(meta['title_candidate'], 'Attention Isolation');
      expect(meta['bibtex'], contains('@inproceedings'));
    });

    test('teks tanpa metadata → pesan jujur; kosong → error', () async {
      const tool = PaperMetadataTool();
      final none = await tool.run({'text': 'tidak ada apa pun di sini'}, _ctx);
      expect(none.isError, isFalse);
      expect(none.content, contains('Tidak ada metadata'));

      final empty = await tool.run({'text': ''}, _ctx);
      expect(empty.isError, isTrue);
    });
  });

  group('RemoteCodeExecutionTool', () {
    test('tanpa env → fail-closed dengan pesan jujur', () async {
      final tool = RemoteCodeExecutionTool(env: {});
      final result = await tool.run({'code': 'print(1)'}, _ctx);
      expect(result.isError, isTrue);
      expect(result.content, contains('TIKO_REMOTE_SANDBOX_URL'));
    });

    test('URL non-https ditolak', () async {
      final tool = RemoteCodeExecutionTool(
        env: {'TIKO_REMOTE_SANDBOX_URL': 'http://sandbox.example.com'},
      );
      final result = await tool.run({'code': 'print(1)'}, _ctx);
      expect(result.isError, isTrue);
      expect(result.content, contains('https'));
    });

    test('eksekusi end-to-end ke sandbox tiruan loopback', () async {
      final sandbox = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(sandbox.close);
      sandbox.listen((request) async {
        final body = jsonDecode(
          await utf8.decoder.bind(request).join(),
        ) as Map<String, dynamic>;
        final response = request.response..headers.contentType = ContentType.json;
        if (body['code'] == 'boom') {
          response.statusCode = 500;
          response.write(jsonEncode({'error': 'runtime exploded'}));
        } else {
          response.statusCode = 200;
          response.write(jsonEncode({'output': 'HALO: ${body['code']}'}));
        }
        await response.close();
      });

      final tool = RemoteCodeExecutionTool(
        env: {'TIKO_REMOTE_SANDBOX_URL': 'http://127.0.0.1:${sandbox.port}'},
      );
      final ok = await tool.run({'code': 'print("halo")'}, _ctx);
      expect(ok.isError, isFalse);
      expect(ok.content, 'HALO: print("halo")');

      final fail = await tool.run({'code': 'boom'}, _ctx);
      expect(fail.isError, isTrue);
      expect(fail.content, contains('runtime exploded'));
    });
  });
}

final _ctx = ToolContext(
  session: Session(id: 'test-session', channel: 'test', userKey: 'test'),
  workspacePath: Directory.systemTemp.path,
);

Future<String> _post(String base, Map<String, dynamic> payload) async {
  final response = await HttpClient().postUrl(Uri.parse(base)).then((req) async {
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode(payload));
    return req.close();
  });
  return utf8.decoder.bind(response).join();
}
