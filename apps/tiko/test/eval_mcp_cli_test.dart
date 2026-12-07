import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';
import 'package:tiko/eval_mcp_cli.dart';

/// Fake server MCP HTTP minimal dengan tool `echo` — klien produksi
/// [HttpMcpClient] dipakai apa adanya lewat [McpToolLoader].
class _EchoMcpServer {
  late final HttpServer server;
  late final String baseUrl;

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final body = await utf8.decodeStream(req);
      if (body.isEmpty) {
        req.response.statusCode = 202;
        await req.response.close();
        return;
      }
      final msg = jsonDecode(body) as Map<String, dynamic>;
      final method = msg['method'] as String?;
      Map<String, dynamic>? result;
      switch (method) {
        case 'initialize':
          result = {
            'protocolVersion': msg['params']['protocolVersion'],
            'serverInfo': {'name': 'echo-mock'},
          };
        case 'tools/list':
          result = {
            'tools': [
              {'name': 'echo', 'description': 'echo'},
            ],
          };
        case 'tools/call':
          final args =
              (msg['params']?['arguments'] as Map<String, dynamic>?) ?? {};
          result = {
            'content': [
              {'type': 'text', 'text': 'echo:${args['text'] ?? ''}'},
            ],
          };
      }
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({
        'jsonrpc': '2.0',
        'id': msg['id'],
        if (result != null) 'result': result,
      }));
      await req.response.close();
    });
  }

  Future<void> close() => server.close(force: true);
}

void main() {
  late _EchoMcpServer srv;
  late McpToolLoader loader;
  late String corpusPath;

  setUp(() async {
    srv = _EchoMcpServer();
    await srv.start();
    final registry = ToolRegistry();
    loader = McpToolLoader(registry, sandbox: SandboxRunner());
    final loaded = await loader.loadServers([
      {
        'id': 'cap',
        'type': 'http',
        'url': srv.baseUrl,
        'allow': ['echo'],
        'risk': 'medium',
      },
    ]);
    assert(loaded == 1, '${loader.statuses}');
    final dir = await Directory.systemTemp.createTemp('tiko-eval-mcp');
    corpusPath = '${dir.path}/corpus.json';
    File(corpusPath).writeAsStringSync(jsonEncode([
      {
        // Klien HTTP membungkus output dalam envelope untrusted_data —
        // kecocokan penuh memakai path terstruktur, teks memakai contains.
        'id': 'echo-halo',
        'tool': 'echo',
        'args': {'text': 'halo'},
        'expect': {'output~': 'echo:halo'},
      },
      {
        'id': 'echo-berisi',
        'tool': 'echo',
        'args': {'text': 'dunia'},
        'expect': {'output~': 'echo:'},
      },
    ]));
  });

  tearDown(() async {
    await loader.closeAll();
    await srv.close();
  });

  test('loader clientById: klien aktif per id, unknown -> null', () {
    expect(loader.clientById('cap'), isNotNull);
    expect(loader.clientById('lain'), isNull);
  });

  test('runEvalMcp: korpus lulus di atas klien produksi, laporan lengkap',
      () async {
    final report = await runEvalMcp(
      loader: loader,
      corpusPath: corpusPath,
    );
    expect(report['server'], 'cap');
    expect(report['total'], 2);
    expect(report['passed'], 2);
    expect(report['failed'], 0);
    expect((report['cases'] as List), hasLength(2));
  });

  test('runEvalMcp: kasus gagal tercatat fail-closed', () async {
    final bad = '${Directory.systemTemp.path}/bad-${DateTime.now().microsecondsSinceEpoch}.json';
    File(bad).writeAsStringSync(jsonEncode([
      {
        'id': 'salah',
        'tool': 'echo',
        'args': {'text': 'x'},
        'expect': {'output~': 'tidak-akan cocok'},
      },
    ]));
    addTearDown(() => File(bad).delete());
    final report = await runEvalMcp(loader: loader, corpusPath: bad);
    expect(report['failed'], 1);
    expect(report['passed'], 0);
  });

  test('runEvalMcp: --server tidak dikenal ditolak dengan daftar ready',
      () async {
    await expectLater(
      runEvalMcp(loader: loader, corpusPath: corpusPath, serverId: 'hantu'),
      throwsA(isA<ArgumentError>().having(
        (e) => e.message,
        'message',
        contains('cap'),
      )),
    );
  });

  test('runEvalMcp: korpus hilang -> FileSystemException', () async {
    await expectLater(
      runEvalMcp(
        loader: loader,
        corpusPath: '/nonexistent/corpus.json',
      ),
      throwsA(isA<FileSystemException>()),
    );
  });
}
