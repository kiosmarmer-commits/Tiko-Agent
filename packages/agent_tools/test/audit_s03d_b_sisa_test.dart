import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/src/mcp/http_client.dart';
import 'package:agent_tools/src/ssrf.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  test('nama domain yang resolve ke IP privat ditolak', () async {
    final client = GuardedClient(
      guard: SsrfGuard(resolver: (_) async => [InternetAddress('10.0.0.5')]),
    );
    await expectLater(
      client.get(Uri.parse('http://rebind.example/token')),
      throwsA(isA<Exception>()),
    );
    client.close();
  });

  test('SSE: banyak event kecil lolos, satu event raksasa ditolak', () async {
    Future<int> read(String body) async {
      final client = BoundedHttpClient(
        MockClient.streaming(
          (_, __) async => http.StreamedResponse(
            Stream.value(utf8.encode(body)),
            200,
          ),
        ),
        maxBytes: 32,
      );
      final response = await client.send(
        http.Request('GET', Uri.parse('https://mcp.example.com')),
      );
      return (await response.stream.toBytes()).length;
    }

    final small = 'data: ok\n\n' * 20;
    expect(await read(small), small.length);
    await expectLater(
      read('data: ${'x' * 100}\n\n'),
      throwsA(isA<http.ClientException>()),
    );
  });
}
