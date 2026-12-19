import 'dart:convert';
import 'dart:io';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('TTS catalog and synthesis payload use daemon contract', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requests = <Map<String, String>>[];
    final subscription = server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      requests.add({'method': request.method, 'path': request.uri.path, 'body': body});
      request.response.headers.contentType = ContentType.json;
      if (request.method == 'GET') {
        request.response.write(jsonEncode({
          'providers': [
            {
              'id': 'edge-tts',
              'label': 'Edge TTS',
              'kind': 'command',
              'requires_api_key': false,
              'active': true,
            },
          ],
        }));
      } else {
        request.response.write(jsonEncode({'ok': true, 'audio_base64': 'AA=='}));
      }
      await request.response.close();
    });
    final client = AgentApiClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      token: 'test-token',
    );

    try {
      final providers = await client.fetchTtsProviders();
      expect(providers.single['id'], 'edge-tts');
      expect(providers.single['active'], true);
      await client.synthesizeTts('Halo', voice: 'id-ID', model: 'voxtral');

      expect(requests[0]['path'], '/v1/voice/tts/providers');
      expect(requests[1]['path'], '/v1/voice/tts');
      final payload = jsonDecode(requests[1]['body']!);
      expect(payload['text'], 'Halo');
      expect(payload['voice'], 'id-ID');
      expect(payload['model'], 'voxtral');
    } finally {
      client.close();
      await subscription.cancel();
      await server.close(force: true);
    }
  });
}
