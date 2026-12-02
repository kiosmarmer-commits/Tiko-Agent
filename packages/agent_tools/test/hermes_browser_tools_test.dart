import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

class _NoopSsrf extends SsrfGuard {
  @override
  Future<String?> checkUrl(String url) async => null;
}

void main() {
  final session = Session(id: 's1', channel: 'cli', userKey: 'u1');
  final ctx = ToolContext(session: session, workspacePath: '.');

  Map<String, dynamic> jsonOf(ToolResult r) =>
      jsonDecode(r.content) as Map<String, dynamic>;

  group('LightpandaBrowserTool', () {
    test('spec memuat endpoint dan action set CDP', () {
      final tool = LightpandaBrowserTool(
          wsEndpoint: 'ws://127.0.0.1:9222', timeout: const Duration(seconds: 5));
      expect(tool.spec.name, 'lightpanda_browser');
      final actions =
          (tool.spec.inputSchema['properties']['action']['enum'] as List)
              .cast<String>();
      expect(actions, containsAll(['open', 'navigate', 'get_content', 'close']));
    });

    test('fail-closed saat endpoint CDP tidak tersedia', () async {
      final tool = LightpandaBrowserTool(
        wsEndpoint: 'ws://127.0.0.1:1',
        timeout: const Duration(seconds: 2),
      );
      final r = await tool.run({'action': 'open'}, ctx);
      expect(r.isError, isTrue);
      expect(jsonOf(r)['error'], isA<String>());
    });

    test('navigate/get_content tanpa open ditolak', () async {
      final tool = LightpandaBrowserTool(
          wsEndpoint: 'ws://127.0.0.1:9222', timeout: const Duration(seconds: 2));
      final r = await tool.run({'action': 'navigate', 'url': 'https://x.test'}, ctx);
      expect(r.isError, isTrue);
      expect(jsonOf(r)['error'], contains('Session not opened'));
    });
  });

  group('CamofoxBrowserTool', () {
    test('status awal: tidak berjalan', () async {
      final tool = CamofoxBrowserTool(executablePath: '/nonexistent/camoufox');
      final r = await tool.run({'action': 'status'}, ctx);
      expect(r.isError, isFalse);
      expect(jsonOf(r)['running'], isFalse);
    });

    test('start fail-closed bila binary tidak ada', () async {
      final tool = CamofoxBrowserTool(executablePath: '/nonexistent/camoufox');
      final r = await tool.run({'action': 'start', 'url': 'https://x.test'}, ctx);
      expect(r.isError, isTrue);
      expect(jsonOf(r)['error'], contains('tidak ditemukan'));
    });

    test('stop tanpa proses = not_running', () async {
      final tool = CamofoxBrowserTool(executablePath: '/nonexistent/camoufox');
      final r = await tool.run({'action': 'stop'}, ctx);
      expect(r.isError, isFalse);
      expect(jsonOf(r)['status'], 'not_running');
    });

    test('action tak dikenal = error', () async {
      final tool = CamofoxBrowserTool(executablePath: '/nonexistent/camoufox');
      final r = await tool.run({'action': 'purge'}, ctx);
      expect(r.isError, isTrue);
    });
  });

  group('NousPortalBrowserTool', () {
    test('fail-closed tanpa API key', () async {
      final tool = NousPortalBrowserTool(
        apiKey: '',
        baseUrl: 'https://api.nousresearch.test',
        httpClient: MockClient((_) async => http.Response('{}', 200)),
        ssrf: _NoopSsrf(),
      );
      final r = await tool.run({'url': 'https://example.test'}, ctx);
      expect(r.isError, isTrue);
      expect(jsonOf(r)['error'], contains('API key'));
    });

    test('POST /v1/browser/sessions dengan shape benar', () async {
      final requests = <http.Request>[];
      final tool = NousPortalBrowserTool(
        apiKey: 'k-test',
        baseUrl: 'https://api.nousresearch.test',
        httpClient: MockClient((req) async {
          requests.add(req);
          return http.Response(
              jsonEncode({
                'url': 'https://example.test',
                'status': 'ok',
                'content': '<html>halo</html>',
              }),
              200);
        }),
        ssrf: _NoopSsrf(),
      );
      final r = await tool.run({'url': 'https://example.test'}, ctx);
      expect(r.isError, isFalse);
      expect(requests, hasLength(1));
      expect(requests.single.method, 'POST');
      expect(requests.single.url.toString(),
          'https://api.nousresearch.test/v1/browser/sessions');
      expect(requests.single.headers['Authorization'], 'Bearer k-test');
      final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
      expect(body['url'], 'https://example.test');
      final out = jsonOf(r);
      expect(out['content'], '<html>halo</html>');
      expect(out['status'], 'ok');
    });

    test('HTTP 401 fail-closed dengan pesan auth', () async {
      final tool = NousPortalBrowserTool(
        apiKey: 'bad',
        baseUrl: 'https://api.nousresearch.test',
        httpClient: MockClient((_) async => http.Response('{}', 401)),
        ssrf: _NoopSsrf(),
      );
      final r = await tool.run({'url': 'https://example.test'}, ctx);
      expect(r.isError, isTrue);
      expect(jsonOf(r)['error'], contains('auth ditolak'));
    });

    test('HTTP 500 fail-closed', () async {
      final tool = NousPortalBrowserTool(
        apiKey: 'k',
        baseUrl: 'https://api.nousresearch.test',
        httpClient: MockClient((_) async => http.Response('{}', 500)),
        ssrf: _NoopSsrf(),
      );
      final r = await tool.run({'url': 'https://example.test'}, ctx);
      expect(r.isError, isTrue);
      expect(jsonOf(r)['error'], contains('HTTP 500'));
    });

    test('url kosong ditolak', () async {
      final tool = NousPortalBrowserTool(
        apiKey: 'k',
        baseUrl: 'https://api.nousresearch.test',
        httpClient: MockClient((_) async => http.Response('{}', 200)),
        ssrf: _NoopSsrf(),
      );
      final r = await tool.run({'url': ''}, ctx);
      expect(r.isError, isTrue);
    });
  });
}
