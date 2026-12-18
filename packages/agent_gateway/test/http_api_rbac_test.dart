import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

void main() {
  late HttpApiServer server;
  late HttpClient client;

  setUp(() async {
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'test-secret',
      apiKeys: parseApiKeysSpec(
        'viewer-key:viewer;operator-key:operator;admin-key:admin',
      ),
      port: 0,
    );
    await server.start();
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.stop();
  });

  Future<HttpClientResponse> send(
    String method,
    String path, {
    Map<String, String> headers = const {},
  }) async {
    final uri = Uri.parse('http://127.0.0.1:${server.boundPort}$path');
    final req = await client.openUrl(method, uri);
    headers.forEach(req.headers.set);
    return req.close();
  }

  test('parseApiKeysSpec: format valid, role invalid diabaikan (fail-closed)',
      () {
    final parsed = parseApiKeysSpec(
      'k1:viewer; k2:OPERATOR ;k3:admin;;k4:;:viewer;k5:hacker',
    );
    expect(parsed, {
      'k1': 'viewer',
      'k2': 'operator',
      'k3': 'admin',
    });
    expect(parseApiKeysSpec(''), isEmpty);
  });

  test('viewer: GET diterima, POST ditolak 403', () async {
    final get = await send(
      'GET',
      '/v1/status',
      headers: {'Authorization': 'Bearer viewer-key'},
    );
    expect(get.statusCode, isNot(401));
    expect(get.statusCode, isNot(403));

    final post = await send(
      'POST',
      '/v1/message',
      headers: {
        'Authorization': 'Bearer viewer-key',
        'Content-Type': 'application/json',
      },
    );
    expect(post.statusCode, 403);
    final body = jsonDecode(await utf8.decoder.bind(post).join())
        as Map<String, dynamic>;
    expect(body['code'], 'forbidden');
  });

  test('operator: POST diterima, DELETE dan path destruktif ditolak 403',
      () async {
    final post = await send(
      'POST',
      '/v1/message',
      headers: {
        'Authorization': 'Bearer operator-key',
        'Content-Type': 'application/json',
      },
    );
    expect(post.statusCode, isNot(401));
    expect(post.statusCode, isNot(403));

    final del = await send(
      'DELETE',
      '/v1/sessions/s1',
      headers: {'Authorization': 'Bearer operator-key'},
    );
    expect(del.statusCode, 403);

    final config = await send(
      'POST',
      '/v1/config',
      headers: {
        'Authorization': 'Bearer operator-key',
        'Content-Type': 'application/json',
      },
    );
    expect(config.statusCode, 403);

    final backup = await send(
      'POST',
      '/v1/backup',
      headers: {
        'Authorization': 'Bearer operator-key',
        'Content-Type': 'application/json',
      },
    );
    expect(backup.statusCode, 403);

    final authPath = await send(
      'POST',
      '/v1/auth/ticket',
      headers: {
        'Authorization': 'Bearer operator-key',
        'Content-Type': 'application/json',
      },
    );
    // Tiket WS setara izin mengirim pesan: operator boleh mencetak tiket
    // (role dievaluasi terhadap POST /v1/messages), viewer tetap 401.
    expect(authPath.statusCode, 200);
    final ticketBody =
        jsonDecode(await utf8.decoder.bind(authPath).join())
            as Map<String, dynamic>;
    expect(ticketBody['ticket'], isNotEmpty);
  });

  test('viewer tidak bisa mencetak tiket WS (401)', () async {
    final res = await send(
      'POST',
      '/v1/auth/ticket',
      headers: {'Authorization': 'Bearer viewer-key'},
    );
    expect(res.statusCode, 401);
  });

  test('WS /v1/stream: API key operator/admin diterima, viewer ditolak 401',
      () async {
    Future<String> wsHandshakeStatus(String key) async {
      final socket = await Socket.connect(
        '127.0.0.1',
        server.boundPort,
        timeout: const Duration(seconds: 10),
      );
      final keyHeader = base64Encode(
        List<int>.generate(16, (i) => (i * 7 + 3) & 0xFF),
      );
      socket.write(
        'GET /v1/stream HTTP/1.1\r\n'
        'Host: 127.0.0.1:${server.boundPort}\r\n'
        'Upgrade: websocket\r\n'
        'Connection: Upgrade\r\n'
        'Sec-WebSocket-Key: $keyHeader\r\n'
        'Sec-WebSocket-Version: 13\r\n'
        'Authorization: Bearer $key\r\n\r\n',
      );
      final statusLine = await socket
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first;
      socket.destroy();
      return statusLine;
    }

    expect(
      (await wsHandshakeStatus('operator-key')).contains('101'),
      isTrue,
      reason: 'operator harus bisa membuka WS (setara POST /v1/messages)',
    );
    expect(
      (await wsHandshakeStatus('admin-key')).contains('101'),
      isTrue,
    );
    expect(
      (await wsHandshakeStatus('viewer-key')).contains('401'),
      isTrue,
      reason: 'viewer (GET/HEAD saja) tetap ditolak (fail-closed)',
    );
  });

  test('admin: DELETE dan path destruktif diterima', () async {
    final del = await send(
      'DELETE',
      '/v1/sessions/tidak-ada',
      headers: {'Authorization': 'Bearer admin-key'},
    );
    expect(del.statusCode, isNot(401));
    expect(del.statusCode, isNot(403));
  });

  test('API key tidak dikenal → 401', () async {
    final res = await send(
      'GET',
      '/v1/status',
      headers: {'Authorization': 'Bearer tidak-terdaftar'},
    );
    expect(res.statusCode, 401);
  });

  test('token utama tetap akses penuh (regresi)', () async {
    final res = await send(
      'DELETE',
      '/v1/sessions/tidak-ada',
      headers: {'Authorization': 'Bearer test-secret'},
    );
    expect(res.statusCode, isNot(401));
    expect(res.statusCode, isNot(403));
  });

  test('viewer bisa GET /health tanpa role check', () async {
    final res = await send('GET', '/health');
    expect(res.statusCode, 200);
  });
}
