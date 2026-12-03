// Test webhook inbound universal `/webhooks/custom/{id}` (docs/05 §3c):
// auth fail-closed (HMAC + secret mentah constant-time), tiga mode routing
// (session/job/event), fail-soft konfigurasi, dan integrasi WebhookEndpoint.
// Deterministik — server mock di 127.0.0.1:0, tanpa jaringan eksternal.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_gateway/agent_gateway.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

const _secret = 'rahasia-endpoint-minimal-16-karakter';

CustomWebhookConfig _cfg(String mode, {String target = ''}) =>
    CustomWebhookConfig(id: 'ci', secret: _secret, mode: mode, target: target);

Uri _u(HttpServer s, String path) => Uri(
      scheme: 'http', host: '127.0.0.1', port: s.port, path: path);

Future<HttpServer> _server(Future<void> Function(HttpRequest) onReq) async {
  final server = await HttpServer.bind('127.0.0.1', 0);
  server.listen((req) async {
    try {
      await onReq(req);
    } catch (_) {
      req.response.statusCode = 500;
      await req.response.close();
    }
  });
  return server;
}

Future<(int, Map<String, dynamic>)> _post(
  Uri base,
  String id, {
  Object? payload,
  Map<String, String> headers = const {},
}) async {
  final client = HttpClient();
  try {
    final req = await client.openUrl(
      'POST',
      Uri.parse('$base/webhooks/custom/$id'),
    );
    headers.forEach(req.headers.set);
    final body = payload == null ? '' : jsonEncode(payload);
    req.add(utf8.encode(body));
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    return (
      res.statusCode,
      text.isEmpty ? <String, dynamic>{} : jsonDecode(text) as Map<String, dynamic>,
    );
  } finally {
    client.close(force: true);
  }
}

String _hmac(String body, String secret) =>
    'sha256=${Hmac(sha256, utf8.encode(secret)).convert(utf8.encode(body))}';

void main() {
  group('CustomWebhookRegistry.load', () {
    test('file hilang → kosong', () async {
      final tmp = await Directory.systemTemp.createTemp('whin');
      addTearDown(() => tmp.delete(recursive: true));
      final reg = CustomWebhookRegistry(path: '${tmp.path}/webhooks_in.json');
      expect(reg.load(), isEmpty);
    });

    test('entri invalid dilewati, valid dimuat, file korup → kosong',
        () async {
      final tmp = await Directory.systemTemp.createTemp('whin');
      addTearDown(() => tmp.delete(recursive: true));
      final f = File('${tmp.path}/webhooks_in.json');
      await f.writeAsString(jsonEncode({
        'webhooks': [
          {'id': 'ok', 'secret': _secret, 'mode': 'session', 'target': 's1'},
          {'id': 'bad secret', 'secret': _secret},
          {'id': 'short', 'secret': 'pendek'},
          {'id': 'weird', 'secret': _secret, 'mode': 'aliens'},
        ],
      }));
      final issues = <String>[];
      final reg = CustomWebhookRegistry(path: f.path);
      final cfgs = reg.load(onIssue: issues.add);
      expect(cfgs.length, 1);
      expect(cfgs.first.id, 'ok');
      expect(issues.length, 3);

      await f.writeAsString('{korup');
      expect(reg.load(), isEmpty);
    });
  });

  group('CustomWebhookRegistry.handle', () {
    late Directory tmp;
    late HttpServer server;
    final received = <InboundMessage>[];
    final emitted = <String>[];
    String? triggeredJob;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('whin-handle');
      received.clear();
      emitted.clear();
      triggeredJob = null;
    });

    tearDown(() async {
      await server.close(force: true);
      await tmp.delete(recursive: true);
    });

    Future<void> start(List<CustomWebhookConfig> cfgs) async {
      final f = File('${tmp.path}/webhooks_in.json');
      await f.writeAsString(jsonEncode({
        'webhooks': [for (final c in cfgs) c.toJson()],
      }));
      final reg = CustomWebhookRegistry(
        path: f.path,
        onMessage: (m) async => received.add(m),
        jobTrigger: (id) async {
          triggeredJob = id;
          return id == 'ada';
        },
        emit: (type, data) => emitted.add(type),
      );
      server = await _server(
        (req) => reg.handle(req, req.uri.pathSegments.last),
      );
    }

    test('unknown id → 404, non-POST → 405, tanpa auth → 401', () async {
      await start([_cfg('session')]);
      final (s1, _) = await _post(_u(server, ""), 'tidakada', payload: {});
      expect(s1, 404);

      final client = HttpClient();
      final req = await client.openUrl(
        'GET',
        _u(server, '/webhooks/custom/ci'),
      );
      final res = await req.close();
      await res.drain<void>();
      expect(res.statusCode, 405);
      client.close(force: true);

      final (s3, _) = await _post(_u(server, ""), 'ci', payload: {'text': 'x'});
      expect(s3, 401);
    });

    test('auth HMAC valid → 200; HMAC salah → 401; secret mentah valid → 200',
        () async {
      await start([_cfg('event')]);
      final body = jsonEncode({'a': 1});
      final (s1, _) = await _post(
        _u(server, ""),
        'ci',
        payload: {'a': 1},
        headers: {'x-tiko-signature': _hmac(body, _secret)},
      );
      expect(s1, 200);

      final (s2, _) = await _post(
        _u(server, ""),
        'ci',
        payload: {'a': 1},
        headers: {'x-tiko-signature': _hmac(body, 'secret-salah-16-karakter')},
      );
      expect(s2, 401);

      final (s3, b3) = await _post(
        _u(server, ""),
        'ci',
        payload: {'a': 1},
        headers: {'x-webhook-secret': _secret},
      );
      expect(s3, 200);
      expect(b3['event'], 'webhook.custom.ci');
      expect(emitted.length, 2,
          reason: 'post HMAC-valid dan secret-mentah sama-sama sukses');
    });

    test('mode session: text diteruskan; tanpa text → JSON dump; target dipakai',
        () async {
      await start([_cfg('session', target: 'sess-utama')]);
      final (s1, _) = await _post(_u(server, ""), 'ci', payload: {
        'text': 'deploy gagal',
        'user': 'github',
      }, headers: {
        'x-webhook-secret': _secret,
      });
      expect(s1, 200);
      expect(received.length, 1);
      expect(received.first.channel, 'webhook');
      expect(received.first.sessionKey, 'sess-utama');
      expect(received.first.userKey, 'github');
      expect(received.first.text, 'deploy gagal');
      expect(received.first.meta['webhook_id'], 'ci');

      final (s2, _) = await _post(_u(server, ""), 'ci', payload: {
        'ref': 'main',
      }, headers: {
        'x-webhook-secret': _secret,
      });
      expect(s2, 200);
      expect(received.last.text, '{"ref":"main"}');
    });

    test('mode job: trigger run-now; job tidak ada/target kosong → gagal',
        () async {
      await start([
        _cfg('job', target: 'ada'),
        const CustomWebhookConfig(id: 'tanpa', secret: _secret, mode: 'job'),
      ]);
      final (s1, _) = await _post(_u(server, ""), 'ci', payload: {},
          headers: {'x-webhook-secret': _secret});
      expect(s1, 200);
      expect(triggeredJob, 'ada');

      final (s2, _) = await _post(_u(server, ""), 'tanpa', payload: {},
          headers: {'x-webhook-secret': _secret});
      expect(s2, 503);
    });

    test('payload array → 400 (fail-closed)', () async {
      await start([_cfg('session')]);
      final client = HttpClient();
      final req = await client.openUrl(
        'POST',
        _u(server, '/webhooks/custom/ci'),
      );
      req.headers.set('x-webhook-secret', _secret);
      req.add(utf8.encode('[1,2,3]'));
      final res = await req.close();
      final body = jsonDecode(await res.transform(utf8.decoder).join());
      expect(res.statusCode, 400);
      expect(body['ok'], isFalse);
      client.close(force: true);
    });
  });

  group('WebhookEndpoint integrasi custom', () {
    test('route /webhooks/custom/{id} diteruskan ke registry', () async {
      final tmp = await Directory.systemTemp.createTemp('whin-endpoint');
      addTearDown(() => tmp.delete(recursive: true));
      final f = File('${tmp.path}/webhooks_in.json');
      await f.writeAsString(jsonEncode({
        'webhooks': [_cfg('event').toJson()],
      }));
      final emitted = <String>[];
      final reg = CustomWebhookRegistry(
        path: f.path,
        emit: (type, _) => emitted.add(type),
      );
      final endpoint = WebhookEndpoint(
        custom: reg,
        onMessage: (_) async {},
      );
      final server = await _server(
        (req) => endpoint.handle(req, req.uri.path),
      );

      final client = HttpClient();
      final req = await client.openUrl(
        'POST',
        _u(server, '/webhooks/custom/ci'),
      );
      req.headers.set('x-webhook-secret', _secret);
      req.add(utf8.encode('{}'));
      final res = await req.close();
      expect(res.statusCode, 200);
      await res.drain<void>();

      final req2 = await client.openUrl(
        'POST',
        _u(server, '/webhooks/custom/tidak/ada'),
      );
      final res2 = await req2.close();
      await res2.drain<void>();
      expect(res2.statusCode, 404);
      client.close(force: true);
      await server.close(force: true);
      expect(emitted, ['webhook.custom.ci']);
    });
  });
}
