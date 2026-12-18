import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  late HttpServer server;
  late String base;
  var requestCount = 0;

  setUp(() async {
    requestCount = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      requestCount++;
      await utf8.decodeStream(req);
      req.response.statusCode = 401;
      req.response.write(jsonEncode({'error': 'unauthorized'}));
      await req.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  test('HTTP 4xx permanen tidak di-retry', () async {
    final provider = HttpMemoryProvider(
      config: HttpMemoryProviderConfig(
        baseUrl: base,
        apiKey: 'kunci-salah',
        maxRetries: 3,
      ),
    );
    await expectLater(
      provider.upsert(const MemoryRecord(id: '1', text: 'satu')),
      throwsA(isA<HttpException>()),
    );
    expect(
      requestCount,
      1,
      reason:
          '401 adalah kegagalan permanen — retry hanya menunda '
          'kegagalan (doc: "retries transient failures")',
    );
    await provider.close();
  });

  test('HTTP 5xx tetap di-retry (transien)', () async {
    await server.close(force: true);
    requestCount = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      requestCount++;
      await utf8.decodeStream(req);
      req.response.statusCode = 503;
      await req.response.close();
    });
    final provider = HttpMemoryProvider(
      config: HttpMemoryProviderConfig(
        baseUrl: base,
        apiKey: 'kunci',
        maxRetries: 2,
        retryDelay: const Duration(milliseconds: 1),
      ),
    );
    await expectLater(
      provider.upsert(const MemoryRecord(id: '1', text: 'satu')),
      throwsA(isA<HttpException>()),
    );
    expect(requestCount, 3, reason: '1 percobaan awal + 2 retry');
    await provider.close();
  });
}
