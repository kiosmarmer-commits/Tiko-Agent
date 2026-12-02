import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// `webhook_post` — POST JSON outbound dengan SSRF guard, HMAC opsional,
/// retry terbatas. Jaringan nyata tidak dipakai (MockClient) dan DNS
/// di-stub agar test deterministik tanpa jaringan.
class _NoopSsrf extends SsrfGuard {
  @override
  Future<String?> checkUrl(String url) async => null;
}

void main() {
  late Directory tmp;
  late Session session;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('tiko_webhook_');
    session = Session(id: 's', channel: 'cli', userKey: 'u');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  ToolContext ctx() => ToolContext(session: session, workspacePath: tmp.path);

  test('POST sukses mengembalikan status + body', () async {
    final client = MockClient((req) async {
      expect(req.method, 'POST');
      expect(req.url.host, 'example.test');
      expect(req.headers['Content-Type'], contains('application/json'));
      return http.Response('{"ok":true}', 200);
    });
    final tool = WebhookPostTool(client: client, ssrf: _NoopSsrf());
    final res = await tool.run({
      'url': 'https://example.test/hook',
      'payload': {'a': 1},
    }, ctx());
    expect(res.isError, isFalse);
    expect(res.content, contains('HTTP 200'));
  });

  test('5xx dipakai ulang sesuai retries lalu error jujur', () async {
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      return http.Response('boom', 500);
    });
    final tool = WebhookPostTool(client: client, ssrf: _NoopSsrf());
    final res = await tool.run({
      'url': 'https://example.test/hook',
      'payload': {},
      'retries': 2,
      'timeout_sec': 5,
    }, ctx());
    expect(calls, 3); // 1 percobaan awal + 2 retry.
    expect(res.isError, isTrue);
    expect(res.content, contains('HTTP 500'));
  });

  test('signature HMAC ditambahkan dari env secret', () async {
    String? sig;
    final client = MockClient((req) async {
      sig = req.headers['X-Tiko-Signature'];
      return http.Response('', 204);
    });
    final tool = WebhookPostTool(
      client: client,
      env: {'TIKO_TEST_SECRET': 'rahasia'},
      ssrf: _NoopSsrf(),
    );
    final res = await tool.run({
      'url': 'https://example.test/hook',
      'payload': {'b': 2},
      'secret_env': 'TIKO_TEST_SECRET',
    }, ctx());
    expect(res.isError, isFalse);
    expect(sig, isNotNull);
    expect(sig, startsWith('sha256='));
    expect(sig!.length, 'sha256='.length + 64);
  });

  test('secret env hilang → fail-closed, tidak kirim', () async {
    var called = false;
    final client = MockClient((req) async {
      called = true;
      return http.Response('', 200);
    });
    final tool = WebhookPostTool(client: client, env: const {}, ssrf: _NoopSsrf());
    final res = await tool.run({
      'url': 'https://example.test/hook',
      'payload': {},
      'secret_env': 'TIKO_TIDAK_ADA',
    }, ctx());
    expect(res.isError, isTrue);
    expect(called, isFalse);
  });

  test('payload non-objek ditolak', () async {
    final client = MockClient((req) async => http.Response('', 200));
    final tool = WebhookPostTool(client: client);
    final res = await tool.run({
      'url': 'https://example.test/hook',
      'payload': 'bukan-objek',
    }, ctx());
    expect(res.isError, isTrue);
  });
}

