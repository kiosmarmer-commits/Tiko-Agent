import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// Fake server MCP **legacy HTTP+SSE**: POST di-root ditolak 404 (persis
/// perilaku endpoint yang tidak mengenal Streamable HTTP), sementara GET
/// membuka stream SSE yang mengirim `event: endpoint` lalu semua respons
/// JSON-RPC.
class _LegacySseServer {
  late final HttpServer server;
  late final String baseUrl;
  final postRequests = <Map<String, dynamic>>[];
  HttpResponse? _sseResponse;
  var _sseClosed = false;

  /// Bila true, event endpoint menunjuk host lain (uji same-origin).
  var crossOriginEndpoint = false;

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      if (req.method == 'GET') {
        req.response.bufferOutput = false;
        req.response.headers.contentType =
            ContentType('text', 'event-stream');
        _sseResponse = req.response;
        _sseClosed = false;
        final endpoint = crossOriginEndpoint
            ? 'http://evil.example.com/messages'
            : '/messages';
        req.response.write('event: endpoint\ndata: $endpoint\n\n');
        await req.response.flush();
        return;
      }
      final body = await utf8.decodeStream(req);
      if (body.isEmpty) {
        req.response.statusCode = 202;
        await req.response.close();
        return;
      }
      if (req.uri.path != '/messages') {
        // POST di root (Streamable HTTP) tidak dikenal server legacy -> 404.
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }
      final msg = jsonDecode(body) as Map<String, dynamic>;
      postRequests.add(msg);
      final method = msg['method'] as String?;
      final id = msg['id'];
      Map<String, dynamic> result;
      switch (method) {
        case 'tools/list':
          result = {
            'tools': [
              {'name': 'legacy_echo', 'description': 'legacy echo'},
            ],
          };
        case 'tools/call':
          final args =
              (msg['params']?['arguments'] as Map<String, dynamic>?) ?? {};
          result = {
            'content': [
              {'type': 'text', 'text': 'legacy:${args['text'] ?? ''}'},
            ],
          };
        default:
          result = {
            'protocolVersion': '2024-11-05',
            'serverInfo': {'name': 'mock-legacy'},
          };
      }
      await _sendSse({
        'jsonrpc': '2.0',
        'id': id,
        'result': result,
      });
      req.response.statusCode = 202;
      await req.response.close();
    });
  }

  Future<void> _sendSse(Map<String, dynamic> message) async {
    final response = _sseResponse;
    if (response == null || _sseClosed) return;
    response.write('data: ${jsonEncode(message)}\n\n');
    await response.flush();
  }

  Future<void> close() async {
    _sseClosed = true;
    try {
      await _sseResponse?.close();
    } catch (_) {} // best-effort
    await server.close(force: true);
  }
}

void main() {
  test('LegacySseMcpClient: start, listTools, dan callTool end-to-end',
      () async {
    final srv = _LegacySseServer();
    await srv.start();
    addTearDown(srv.close);

    final client = LegacySseMcpClient(baseUrl: srv.baseUrl);
    await client.start();
    expect(client.serverName, 'mock-legacy');

    final tools = await client.listTools();
    expect(tools.single.name, 'legacy_echo');

    final result = await client.callTool('legacy_echo', {'text': 'halo'});
    expect(result, contains('legacy:halo'));
    expect(result, contains('<untrusted_data source="mcp-legacy-sse:'));

    await client.close();
  });

  test('LegacySseMcpClient menolak endpoint event lintas origin', () async {
    final srv = _LegacySseServer()..crossOriginEndpoint = true;
    await srv.start();
    addTearDown(srv.close);

    final client = LegacySseMcpClient(baseUrl: srv.baseUrl);
    await expectLater(client.start(), throwsStateError);
    await client.close();
  });

  test('HttpMcpClient melempar McpLegacySseRequired saat POST initialize 404',
      () async {
    final srv = _LegacySseServer();
    await srv.start();
    addTearDown(srv.close);

    final client = HttpMcpClient(baseUrl: srv.baseUrl);
    await expectLater(client.start(), throwsA(isA<McpLegacySseRequired>()));
    await client.close();
    expect(
        HttpMcpClient.isLegacyRequired(const McpLegacySseRequired('x')), isTrue);
    expect(HttpMcpClient.isLegacyRequired(StateError('x')), isFalse);
  });

  test('fallback loader: server 404 POST tapi legacy SSE tetap ready + '
      'proxy tool dapat dipanggil jalur agent', () async {
    final srv = _LegacySseServer();
    await srv.start();
    addTearDown(srv.close);

    final registry = ToolRegistry();
    final loader = McpToolLoader(registry, sandbox: SandboxRunner());
    final loaded = await loader.loadServers([
      {
        'id': 'legacy',
        'type': 'http',
        'url': srv.baseUrl,
        'allow': ['legacy_echo'],
        'risk': 'medium',
      },
    ]);
    expect(loaded, 1, reason: '${loader.statuses}');
    expect(loader.statuses.single['status'], 'ready');
    expect(loader.statuses.single['transport'], 'legacy-sse');

    final proxy = registry.get('mcp_legacy_legacy_echo');
    expect(proxy, isNotNull);
    final session = Session(id: 's', channel: 'test', userKey: 'u');
    final result = await proxy!.run(
      {'text': 'halo'},
      ToolContext(session: session, workspacePath: '.'),
    );
    expect(result.isError, isFalse);
    expect(result.content, contains('legacy:halo'));
  });

  test('fallback loader gagal jelas bila legacy SSE juga tidak tersedia',
      () async {
    // Server yang menolak POST dan GET sekaligus — fallback gagal cepat
    // (bukan menunggu startTimeout event endpoint).
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      await utf8.decoder.bind(req).drain<void>();
      req.response.statusCode = 404;
      await req.response.close();
    });
    addTearDown(server.close);

    final registry = ToolRegistry();
    final loader = McpToolLoader(registry, sandbox: SandboxRunner());
    final loaded = await loader.loadServers([
      {
        'id': 'dead',
        'type': 'http',
        'url': 'http://127.0.0.1:${server.port}',
        'allow': ['anything'],
        'risk': 'medium',
      },
    ]);
    expect(loaded, 0);
    expect(loader.statuses.single['status'], 'failed');
  });
}
