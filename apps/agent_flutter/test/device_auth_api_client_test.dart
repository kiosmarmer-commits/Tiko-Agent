import 'dart:convert';
import 'dart:io';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('device challenge and proof use daemon contract', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requests = <Map<String, String>>[];
    final subscription = server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      requests.add({'path': request.uri.path, 'body': body});
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path == '/v1/device/challenge') {
        request.response.write(jsonEncode({
          'device_id': 'laptop',
          'nonce': 'nonce-1',
          'expires_at': '2026-12-19T03:00:00Z',
        }));
      } else {
        request.response.write(jsonEncode({
          'ok': true,
          'token': 'tiko_devsession_test',
          'expires_at': '2026-12-19T03:10:00Z',
        }));
      }
      await request.response.close();
    });
    final client = AgentApiClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      token: 'test-token',
    );

    try {
      final challenge = await client.requestDeviceChallenge('laptop');
      expect(challenge['nonce'], 'nonce-1');
      final session = await client.authenticateDevice(
        'laptop',
        'nonce-1',
        'c2lnbmF0dXJl',
      );
      expect(session['ok'], true);
      expect(requests[0]['path'], '/v1/device/challenge');
      expect(requests[1]['path'], '/v1/device/auth');
      final payload = jsonDecode(requests[1]['body']!);
      expect(payload['device_id'], 'laptop');
      expect(payload['nonce'], 'nonce-1');
      expect(payload['signature'], 'c2lnbmF0dXJl');
    } finally {
      client.close();
      await subscription.cancel();
      await server.close(force: true);
    }
  });
}
