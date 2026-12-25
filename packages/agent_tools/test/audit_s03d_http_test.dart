import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

McpHttpServer server({String host = '127.0.0.1', String? token}) =>
    McpHttpServer(
      agent: McpAgent(
        serverName: 't',
        serverVersion: '0',
        tools: [],
        input: const Stream<String>.empty(),
        output: (_) {},
      ),
      host: host,
      authToken: token,
      maxBodyBytes: 64,
    );

void main() {
  test('non-loopback tanpa token ditolak', () async {
    await expectLater(server(host: '0.0.0.0').serve(), throwsStateError);
  });

  test('non-loopback dengan token pendek ditolak', () async {
    await expectLater(
      server(host: '0.0.0.0', token: 'rahasia').serve(),
      throwsStateError,
    );
  });

  test('non-loopback dengan token minimal 32 karakter diizinkan', () async {
    final s = server(
      host: '0.0.0.0',
      token: '0123456789abcdef0123456789abcdef',
    );
    await s.serve();
    expect(s.isServing, isTrue);
    await s.stop();
  });

  Future<int> post(McpHttpServer s, String body,
      {String? origin, String? authToken}) async {
    final client = HttpClient();
    try {
      final req = await client.post('127.0.0.1', s.boundPort!, '/mcp');
      req.headers.contentType = ContentType.json;
      if (origin != null) req.headers.set('origin', origin);
      if (authToken != null) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $authToken');
      }
      req.contentLength = -1; // chunked
      req.write(body);
      return (await req.close()).statusCode;
    } finally {
      client.close(force: true);
    }
  }

  test('token pendek tidak melewati pemeriksaan Origin', () async {
    const token = 'rahasia';
    final s = server(token: token);
    await s.serve();
    addTearDown(s.stop);
    expect(
      await post(s, '{}', origin: 'http://evil.example', authToken: token),
      403,
    );
  });

  test('body chunked terlalu besar dan Origin asing ditolak', () async {
    final s = server();
    await s.serve();
    addTearDown(s.stop);
    expect(await post(s, '"${'é' * 40}"'), 413);
    expect(await post(s, '{}', origin: 'http://evil.example'), 403);
  });
}
