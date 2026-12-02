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
      expect((card['capabilities'] as Map)['streaming'], isFalse);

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
        'method': 'message/stream',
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
