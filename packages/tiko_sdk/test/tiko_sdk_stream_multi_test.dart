import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:tiko_sdk/tiko_sdk.dart';
import 'package:test/test.dart';

void main() {
  late HttpServer server;
  late TikoClient client;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path == '/v1/auth/ticket') {
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'ticket': 't-1', 'ttl_seconds': 30}));
        await req.response.close();
        return;
      }
      if (req.uri.path == '/v1/stream') {
        final ws = await WebSocketTransformer.upgrade(req);
        ws.add(jsonEncode({'type': 'hello', 'session': 's1'}));
        ws.listen((_) {}, onDone: () {});
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    }, cancelOnError: false);
    client = TikoClient(
      baseUrl: Uri.parse('http://127.0.0.1:${server.port}'),
      apiKey: 'k',
    );
  });

  tearDown(() async {
    client.close();
    await server.close(force: true);
  });

  test('STREAM-MULTI: dua listener menerima event yang sama', () async {
    final stream = await TikoStream.connect(client);
    final got1 = <Map<String, dynamic>>[];
    final got2 = <Map<String, dynamic>>[];
    stream.listen(got1.add);
    stream.listen(got2.add);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(got1.map((e) => e['type']), contains('hello'));
    expect(got2.map((e) => e['type']), contains('hello'));
    await stream.close();
  });

  test('STREAM-REPLAY: listener telat tetap menerima event lama', () async {
    final stream = await TikoStream.connect(client);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final got = <Map<String, dynamic>>[];
    stream.listen(got.add);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(got.map((e) => e['type']), contains('hello'));
    await stream.close();
  });
}
