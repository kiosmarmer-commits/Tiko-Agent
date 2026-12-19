import 'dart:convert';
import 'dart:io';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/asset_upload.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('asset MIME allowlist matches the daemon contract', () {
    expect(assetMimeForName('photo.JPG'), 'image/jpeg');
    expect(assetMimeForName('clip.mp4'), 'video/mp4');
    expect(assetMimeForName('notes.pdf'), 'application/pdf');
    expect(assetMimeForName('script.sh'), isNull);
    expect(assetMimeForName('no-extension'), isNull);
    expect(assetMimeForName('trailing.'), isNull);
  });

  test('asset upload sends base64 bytes and filename', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    late Map<String, dynamic> payload;
    final subscription = server.listen((request) async {
      payload = jsonDecode(await utf8.decoder.bind(request).join());
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'ok': true,
        'url': 'http://127.0.0.1/assets/abc',
      }));
      await request.response.close();
    });
    final client = AgentApiClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      token: 'test-token',
    );

    try {
      final result = await client.uploadAsset(
        [1, 2, 3],
        'image/png',
        filename: 'pixel.png',
      );
      expect(result['url'], 'http://127.0.0.1/assets/abc');
      expect(payload['mime'], 'image/png');
      expect(payload['data_base64'], base64Encode([1, 2, 3]));
      expect(payload['filename'], 'pixel.png');
    } finally {
      client.close();
      await subscription.cancel();
      await server.close(force: true);
    }
  });
}
