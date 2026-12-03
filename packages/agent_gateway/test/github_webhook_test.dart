// Test adapter webhook GitHub (docs/05 §3d): HMAC fail-closed
// (signature hilang/salah), ping, ringkasan per event, emit event bus,
// handler null, 405, payload bukan objek. Deterministik — server mock di
// 127.0.0.1:0, tanpa jaringan eksternal.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_gateway/agent_gateway.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

const _secret = 'rahasia-webhook-github-minimal-16k';

String _sig(String body) =>
    'sha256=${Hmac(sha256, utf8.encode(_secret)).convert(utf8.encode(body))}';

class _Record {
  final List<InboundMessage> messages = [];
  final List<(String, Map<String, dynamic>)> events = [];
}

Future<HttpServer> _bindServer(
  GitHubWebhookAdapter adapter,
) async {
  final server = await HttpServer.bind('127.0.0.1', 0);
  server.listen((req) async {
    try {
      await adapter.handle(req);
    } catch (_) {
      req.response.statusCode = 500;
      await req.response.close();
    }
  });
  addTearDown(server.close);
  return server;
}

Future<(int, Map<String, dynamic>)> _post(
  HttpServer server, {
  String? event,
  String? signature,
  Object? payload,
  String method = 'POST',
}) async {
  final client = HttpClient();
  try {
    final req = await client.openUrl(
      method,
      Uri(scheme: 'http', host: '127.0.0.1', port: server.port, path: '/webhooks/github'),
    );
    if (event != null) req.headers.set('x-github-event', event);
    if (signature != null) req.headers.set('x-hub-signature-256', signature);
    final body = payload is String
        ? payload
        : payload == null ? null : jsonEncode(payload);
    if (body != null) req.add(utf8.encode(body));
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

Map<String, dynamic> _pushPayload() => {
      'repository': {'full_name': 'acme/app'},
      'sender': {'login': 'dev1'},
      'commits': [
        {'message': 'feat: tambah fitur'},
        {'message': 'fix: bug'},
      ],
      'head_commit': {'message': 'feat: tambah fitur\nbody lain'},
    };

void main() {
  test('secret pendek ditolak', () {
    expect(() => GitHubWebhookAdapter(secret: 'pendek'), throwsArgumentError);
  });

  test('405 untuk non-POST', () async {
    final adapter = GitHubWebhookAdapter(secret: _secret);
    final server = await _bindServer(adapter);
    final (status, body) = await _post(server, method: 'GET');
    expect(status, 405);
    expect(body['ok'], isFalse);
  });

  test('401 tanpa signature', () async {
    final adapter = GitHubWebhookAdapter(secret: _secret);
    final server = await _bindServer(adapter);
    final (status, _) = await _post(server, event: 'push', payload: _pushPayload());
    expect(status, 401);
  });

  test('401 signature salah', () async {
    final adapter = GitHubWebhookAdapter(secret: _secret);
    final server = await _bindServer(adapter);
    final (status, _) = await _post(
      server,
      event: 'push',
      signature: 'sha256=${'0' * 64}',
      payload: _pushPayload(),
    );
    expect(status, 401);
  });

  test('400 payload bukan objek JSON', () async {
    final adapter = GitHubWebhookAdapter(secret: _secret);
    final server = await _bindServer(adapter);
    final (status, _) = await _post(
      server,
      event: 'push',
      signature: _sig('[1,2]'),
      payload: '[1,2]',
    );
    expect(status, 400);
  });

  test('ping → 200 tanpa deliver', () async {
    final rec = _Record();
    final adapter = GitHubWebhookAdapter(
      secret: _secret,
      onMessage: (m) async => rec.messages.add(m),
      emit: (t, d) => rec.events.add((t, d)),
    );
    final server = await _bindServer(adapter);
    final (status, body) = await _post(
      server,
      event: 'ping',
      signature: _sig('{}'),
      payload: '{}',
    );
    expect(status, 200);
    expect(body['ok'], isTrue);
    expect(rec.messages, isEmpty);
    expect(rec.events, isEmpty);
  });

  test('push valid → pesan + emit + delivered', () async {
    final rec = _Record();
    final adapter = GitHubWebhookAdapter(
      secret: _secret,
      onMessage: (m) async => rec.messages.add(m),
      emit: (t, d) => rec.events.add((t, d)),
    );
    final server = await _bindServer(adapter);
    final payload = _pushPayload();
    final (status, body) = await _post(
      server,
      event: 'push',
      signature: _sig(jsonEncode(payload)),
      payload: payload,
    );
    expect(status, 200);
    expect(body['delivered'], isTrue);
    final msg = rec.messages.single;
    expect(msg.channel, 'webhook');
    expect(msg.userKey, 'github');
    expect(msg.sessionKey, 'github');
    expect(msg.text, contains('[github] push acme/app oleh dev1: 2 commit'));
    expect(msg.text, contains('feat: tambah fitur'));
    expect(msg.meta['github_event'], 'push');
    final (type, data) = rec.events.single;
    expect(type, 'github.webhook.push');
    expect(data['repo'], 'acme/app');
  });

  test('pull_request + issues → ringkasan terformat', () async {
    final rec = _Record();
    final adapter = GitHubWebhookAdapter(
      secret: _secret,
      onMessage: (m) async => rec.messages.add(m),
    );
    final server = await _bindServer(adapter);
    final pr = {
      'action': 'opened',
      'repository': {'full_name': 'acme/app'},
      'sender': {'login': 'dev2'},
      'pull_request': {
        'number': 42,
        'title': 'Tambah fitur X',
        'html_url': 'https://github.com/acme/app/pull/42',
      },
    };
    await _post(server, event: 'pull_request', signature: _sig(jsonEncode(pr)), payload: pr);
    final issue = {
      'action': 'closed',
      'repository': {'full_name': 'acme/app'},
      'sender': {'login': 'dev3'},
      'issue': {
        'number': 7,
        'title': 'Bug A',
        'html_url': 'https://github.com/acme/app/issues/7',
      },
    };
    await _post(server, event: 'issues', signature: _sig(jsonEncode(issue)), payload: issue);
    expect(rec.messages[0].text, contains('PR opened acme/app#42'));
    expect(rec.messages[1].text, contains('issue closed acme/app#7'));
  });

  test('handler null → 200 delivered:false', () async {
    final adapter = GitHubWebhookAdapter(secret: _secret);
    final server = await _bindServer(adapter);
    final payload = _pushPayload();
    final (status, body) = await _post(
      server,
      event: 'push',
      signature: _sig(jsonEncode(payload)),
      payload: payload,
    );
    expect(status, 200);
    expect(body['delivered'], isFalse);
  });

  test('handler error → 500', () async {
    final adapter = GitHubWebhookAdapter(
      secret: _secret,
      onMessage: (_) async => throw StateError('boom'),
    );
    final server = await _bindServer(adapter);
    final payload = _pushPayload();
    final (status, _) = await _post(
      server,
      event: 'push',
      signature: _sig(jsonEncode(payload)),
      payload: payload,
    );
    expect(status, 500);
  });

  test('WebhookEndpoint route /webhooks/github terintegrasi', () async {
    final rec = _Record();
    final endpoint = WebhookEndpoint(
      onMessage: (m) async => rec.messages.add(m),
      github: GitHubWebhookAdapter(
        secret: _secret,
        onMessage: (m) async => rec.messages.add(m),
      ),
    );
    final server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((req) async {
      final path = req.uri.path;
      await endpoint.handle(req, path);
    });
    addTearDown(server.close);
    final client = HttpClient();
    try {
      final payload = _pushPayload();
      final body = jsonEncode(payload);
      final req = await client.openUrl(
        'POST',
        Uri(scheme: 'http', host: '127.0.0.1', port: server.port, path: '/webhooks/github'),
      );
      req.headers.set('x-github-event', 'push');
      req.headers.set('x-hub-signature-256', _sig(body));
      req.add(utf8.encode(body));
      final res = await req.close();
      expect(res.statusCode, 200);
      await res.drain<void>();
      expect(rec.messages, hasLength(1));
    } finally {
      client.close(force: true);
    }
  });

  test('WebhookEndpoint tanpa adapter github → 403', () async {
    final endpoint = WebhookEndpoint(onMessage: (_) async {});
    final server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((req) async {
      await endpoint.handle(req, req.uri.path);
    });
    addTearDown(server.close);
    final client = HttpClient();
    try {
      final req = await client.openUrl(
        'POST',
        Uri(scheme: 'http', host: '127.0.0.1', port: server.port, path: '/webhooks/github'),
      );
      req.add(utf8.encode('{}'));
      final res = await req.close();
      expect(res.statusCode, 403);
      await res.drain<void>();
    } finally {
      client.close(force: true);
    }
  });
}
