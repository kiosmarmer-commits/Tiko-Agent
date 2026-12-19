import 'dart:convert';
import 'dart:io';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fetchClientMobileConfig mengembalikan plist mentah dan body utuh',
      () async {
    const profile =
        '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict/></plist>\n';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requests = <Map<String, dynamic>>[];
    final subscription = server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      requests.add({
        'method': request.method,
        'path': request.uri.path,
        'authorization': request.headers.value('authorization'),
        'body': jsonDecode(body) as Map<String, dynamic>,
      });
      request.response.headers.contentType = ContentType.parse(
        'application/x-apple-aspen-config; charset=utf-8',
      );
      request.response.write(profile);
      await request.response.close();
    });
    final client = AgentApiClient(
      baseUrl: 'http://127.0.0.1:${server.port}',
      token: 'test-token',
    );
    try {
      final result = await client.fetchClientMobileConfig(
        '  laptop-utama  ',
        password: 'test-password',
        days: 30,
      );
      expect(result, profile);
      expect(requests, hasLength(1));
      expect(requests.single['method'], 'POST');
      expect(requests.single['path'], '/v1/tls/clients/mobileconfig');
      expect(requests.single['authorization'], 'Bearer test-token');
      expect(requests.single['body'], {
        'device_id': 'laptop-utama',
        'password': 'test-password',
        'days': 30,
      });
    } finally {
      client.close();
      await subscription.cancel();
      await server.close(force: true);
    }
  });

  test('fetchClientMobileConfig validasi device_id dan days', () async {
    final client = AgentApiClient(
      baseUrl: 'http://127.0.0.1:1',
      token: 'test-token',
    );
    try {
      await expectLater(
        client.fetchClientMobileConfig('   '),
        throwsArgumentError,
      );
      await expectLater(
        client.fetchClientMobileConfig('laptop', days: 0),
        throwsArgumentError,
      );
      await expectLater(
        client.fetchClientMobileConfig('laptop', days: 3651),
        throwsArgumentError,
      );
    } finally {
      client.close();
    }
  });
}
