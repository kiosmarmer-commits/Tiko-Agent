import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

class _FakeClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(
        Stream.value('{"ok":true}'.codeUnits),
        200,
        headers: {'content-type': 'application/json'},
      );
}

class _NoopSsrf extends SsrfGuard {
  @override
  Future<String?> checkUrl(String url) async => null;
}

void main() {
  final session = Session(id: 's', channel: 'cli', userKey: 'u');

  ToolContext ctxWith(EgressPolicy? policy) =>
      ToolContext(session: session, workspacePath: '.', egress: policy);

  group('http_request + egress', () {
    test('host di luar allowlist tool ditolak sebelum request', () async {
      const policy = EgressPolicy(rules: {
        'http_request': EgressToolRule(allowHosts: ['api.example.com']),
      });
      final tool = HttpRequestTool(client: _FakeClient(), ssrf: _NoopSsrf());
      final r = await tool.run(
        {'url': 'https://evil.example.net/x'},
        ctxWith(policy),
      );
      expect(r.isError, isTrue);
      expect(r.content, contains('Egress'));
    });

    test('host di allowlist lolos dan request berjalan', () async {
      const policy = EgressPolicy(rules: {
        'http_request': EgressToolRule(allowHosts: ['api.example.com']),
      });
      final tool = HttpRequestTool(client: _FakeClient(), ssrf: _NoopSsrf());
      final r = await tool.run(
        {'url': 'https://api.example.com/v1/data'},
        ctxWith(policy),
      );
      expect(r.isError, isFalse);
    });

    test('tanpa kebijakan (egress null) perilaku tidak berubah', () async {
      final tool = HttpRequestTool(client: _FakeClient(), ssrf: _NoopSsrf());
      final r = await tool.run(
        {'url': 'https://api.example.com/v1/data'},
        ctxWith(null),
      );
      expect(r.isError, isFalse);
    });

    test('blockAll memblokir tool penuh', () async {
      const policy = EgressPolicy(rules: {
        'http_request': EgressToolRule(blockAll: true),
      });
      final tool = HttpRequestTool(client: _FakeClient(), ssrf: _NoopSsrf());
      final r = await tool.run(
        {'url': 'https://api.example.com/v1/data'},
        ctxWith(policy),
      );
      expect(r.isError, isTrue);
      expect(r.content, contains('diblokir penuh'));
    });
  });

  group('webhook_post + egress', () {
    test('host di dalam allowlist lolos, di luar ditolak', () async {
      const policy = EgressPolicy(rules: {
        'webhook_post': EgressToolRule(allowHosts: ['hooks.example.com']),
      });
      final tool = WebhookPostTool(client: _FakeClient(), ssrf: _NoopSsrf());
      final ok = await tool.run(
        {
          'url': 'https://hooks.example.com/ingest',
          'payload': {'a': 1},
        },
        ctxWith(policy),
      );
      expect(ok.isError, isFalse);

      final blocked = await tool.run(
        {
          'url': 'https://hooks.lain.com/ingest',
          'payload': {'a': 1},
        },
        ctxWith(policy),
      );
      expect(blocked.isError, isTrue);
      expect(blocked.content, contains('Egress'));
    });

    test('default deny tanpa rule memblokir webhook', () async {
      const policy = EgressPolicy(defaultMode: EgressMode.deny);
      final tool = WebhookPostTool(client: _FakeClient(), ssrf: _NoopSsrf());
      final r = await tool.run(
        {
          'url': 'https://hooks.example.com/ingest',
          'payload': {'a': 1},
        },
        ctxWith(policy),
      );
      expect(r.isError, isTrue);
    });
  });

  group('a2a_send + egress', () {
    test('push_url di luar allowlist ditolak sebelum SSRF/jaringan', () async {
      const policy = EgressPolicy(rules: {
        'a2a_send_task': EgressToolRule(allowHosts: ['a2a.example.com']),
      });
      final tool = A2aSendTaskTool(ssrf: _NoopSsrf());
      final r = await tool.run(
        {
          'url': 'https://a2a.example.com/agent',
          'message': 'hai',
          'push_url': 'https://push.lain.com/cb',
        },
        ctxWith(policy),
      );
      expect(r.isError, isTrue);
      expect(r.content, contains('push_url ditolak'));
    });

    test('url utama di luar allowlist ditolak lebih dulu', () async {
      const policy = EgressPolicy(defaultMode: EgressMode.deny);
      final tool = A2aSendTaskTool(ssrf: _NoopSsrf());
      final r = await tool.run(
        {'url': 'https://a2a.example.com/agent', 'message': 'hai'},
        ctxWith(policy),
      );
      expect(r.isError, isTrue);
      expect(r.content, contains('Egress'));
    });
  });
}
