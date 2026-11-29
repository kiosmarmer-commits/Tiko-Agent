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

const _okBody = {
  'results': [
    {
      'url': 'https://a.example/1',
      'title': 'Hasil A',
      'content': 'konten a',
    },
  ],
};

Future<ToolResult> _run(WebSearchTool tool, {String query = 'tes'}) async {
  final session = Session(id: 's', channel: 'cli', userKey: 'u');
  return tool.run(
    {'query': query},
    ToolContext(session: session, workspacePath: '.'),
  );
}

void main() {
  test('R4: 429 di provider pertama lanjut ke provider berikutnya', () async {
    final hosts = <String>[];
    var tavilyCalls = 0;
    final client = MockClient((request) async {
      hosts.add(request.url.host);
      if (request.url.host == '127.0.0.1') {
        return http.Response(jsonEncode({'results': []}), 429,
            headers: {'content-type': 'application/json'});
      }
      if (request.url.host.contains('tavily')) tavilyCalls++;
      return http.Response(jsonEncode(_okBody), 200);
    });
    final tool = WebSearchTool(
      searxngBaseUrl: 'http://127.0.0.1:8080',
      tavilyApiKey: 'tvly-test',
      client: client,
      ssrf: _NoopSsrf(),
    );
    final r = await _run(tool);
    expect(r.isError, isFalse);
    expect(r.content, contains('Hasil A'));
    expect(tavilyCalls, 1);
  });

  test('R4: provider 429 di-backoff dan di-skip di panggilan berikutnya',
      () async {
    var searxCalls = 0;
    final client = MockClient((request) async {
      if (request.url.host == '127.0.0.1') {
        searxCalls++;
        return http.Response(jsonEncode(_okBody), 429);
      }
      return http.Response(jsonEncode(_okBody), 200);
    });
    final tool = WebSearchTool(
      searxngBaseUrl: 'http://127.0.0.1:8080',
      tavilyApiKey: 'tvly-test',
      client: client,
      ssrf: _NoopSsrf(),
    );
    final r1 = await _run(tool, query: 'q1');
    expect(r1.isError, isFalse);
    expect(searxCalls, 1);

    final r2 = await _run(tool, query: 'q2');
    expect(r2.isError, isFalse);
    expect(searxCalls, 1, reason: 'searxng masih backoff, tidak boleh dipanggil ulang');
  });

  test('R4: cache SERP mencegah HTTP call ulang untuk query sama', () async {
    var calls = 0;
    final client = MockClient((request) async {
      if (request.url.host == '127.0.0.1') calls++;
      return http.Response(jsonEncode(_okBody), 200);
    });
    final tool = WebSearchTool(
      searxngBaseUrl: 'http://127.0.0.1:8080',
      client: client,
      ssrf: _NoopSsrf(),
    );
    final r1 = await _run(tool, query: 'cache-key');
    final r2 = await _run(tool, query: 'cache-key');
    expect(r1.isError, isFalse);
    expect(r2.isError, isFalse);
    expect(calls, 1);
  });

  test('R4: 401/403 tetap error konfigurasi tanpa fallback', () async {
    final hosts = <String>[];
    final client = MockClient((request) async {
      hosts.add(request.url.host);
      return http.Response(jsonEncode({'error': 'denied'}), 401);
    });
    final tool = WebSearchTool(
      searxngBaseUrl: 'http://127.0.0.1:8080',
      tavilyApiKey: 'tvly-bad',
      client: client,
      ssrf: _NoopSsrf(),
    );
    final r = await _run(tool, query: 'auth-test');
    expect(r.isError, isTrue);
    expect(r.content, contains('401'));
  });
}
