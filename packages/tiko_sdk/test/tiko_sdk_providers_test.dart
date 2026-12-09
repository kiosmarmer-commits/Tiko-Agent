import 'dart:convert';
import 'dart:io';

import 'package:tiko_sdk/tiko_sdk.dart';
import 'package:test/test.dart';

void _json(HttpRequest req, Object body, {int status = 200}) {
  req.response.statusCode = status;
  req.response.headers.contentType = ContentType.json;
  req.response.write(jsonEncode(body));
  req.response.close();
}

void main() {
  late HttpServer server;
  late TikoClient client;
  var modelsHits = 0;
  Map<String, dynamic>? sessionBody;

  Future<void> handle(HttpRequest req) async {
    final path = req.uri.path;
    final body = await utf8.decoder.bind(req).join();
    if (req.method == 'GET' && path == '/v1/providers/p1/models') {
      modelsHits++;
      _json(req, {
        'provider': 'p1',
        'discovered': true,
        'models': ['m-a', 'm-b'],
        'count': 2,
      });
      return;
    }
    if (req.method == 'POST' && path == '/v1/providers/session') {
      sessionBody =
          body.isEmpty ? const {} : jsonDecode(body) as Map<String, dynamic>;
      _json(req, {'ok': true, 'session': sessionBody?['session']});
      return;
    }
    _json(req, {'error': {'code': 'not_found', 'message': 'no route'}},
        status: 404);
  }

  setUp(() async {
    modelsHits = 0;
    sessionBody = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(handle, cancelOnError: false);
    client = TikoClient(
      baseUrl: Uri.parse('http://127.0.0.1:${server.port}'),
      apiKey: 'kunci-rahasia',
    );
  });

  tearDown(() async {
    client.close();
    await server.close(force: true);
  });

  test('providers.models: GET /v1/providers/<id>/models', () async {
    final out = await client.providers.models('p1');
    expect(modelsHits, 1);
    expect(out['provider'], 'p1');
    expect(out['discovered'], isTrue);
    expect(out['models'], containsAll(['m-a', 'm-b']));
    expect(out['count'], 2);
  });

  test('providers.setSession: POST /v1/providers/session', () async {
    final out = await client.providers.setSession({
      'session': 'cli:default',
      'provider': 'p1',
      'model': 'm-b',
    });
    expect(out['ok'], isTrue);
    expect(sessionBody, isNotNull);
    expect(sessionBody?['session'], 'cli:default');
    expect(sessionBody?['provider'], 'p1');
    expect(sessionBody?['model'], 'm-b');
  });
}
