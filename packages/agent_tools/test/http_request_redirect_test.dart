import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// Redirect http_request harus divalidasi per-hop (SSRF + allowlist);
/// client auto-redirect hanya memvalidasi URL awal. Deterministik: DNS
/// di-inject dan HTTP memakai MockClient (tanpa jaringan).
void main() {
  final publicIp = InternetAddress('93.184.216.34', type: InternetAddressType.IPv4);

  SsrfGuard guard(List<InternetAddress> Function(String host) map) {
    return SsrfGuard(resolver: (host) async => map(host));
  }

  ToolContext ctx() => ToolContext(
        session: Session(id: 's', channel: 'cli', userKey: 'u'),
        workspacePath: '/tmp',
      );

  test('redirect ke domain di luar allowlist ditolak', () async {
    final client = MockClient((req) async {
      return http.Response('', 302, headers: {'location': 'http://other.example/y'});
    });
    final tool = HttpRequestTool(
      domainAllowlist: ['allowed.example'],
      ssrf: guard((_) => [publicIp]),
      client: client,
    );
    final res = await tool.run({'url': 'http://allowed.example/x'}, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('allowlist (redirect)'));
    expect(res.content, contains('other.example'));
  });

  test('redirect ke IP loopback ditolak SSRF', () async {
    final client = MockClient((req) async {
      return http.Response('', 302, headers: {'location': 'http://127.0.0.1:9/z'});
    });
    final tool = HttpRequestTool(
      ssrf: guard((host) => [
            if (host == '127.0.0.1')
              InternetAddress('127.0.0.1', type: InternetAddressType.IPv4)
            else
              publicIp,
          ]),
      client: client,
    );
    final res = await tool.run({'url': 'http://allowed.example/x'}, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('SSRF blocked on redirect'));
  });

  test('rantai redirect melebihi maksimum gagal tertutup', () async {
    final client = MockClient((req) async {
      return http.Response('', 302, headers: {'location': 'http://allowed.example/next'});
    });
    final tool = HttpRequestTool(
      ssrf: guard((_) => [publicIp]),
      client: client,
    );
    final res = await tool.run({'url': 'http://allowed.example/start'}, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('terlalu banyak redirect'));
  });

  test('302 mengubah method menjadi GET; 307 mempertahankan POST body', () async {
    final methods = <String>[];
    final bodies = <String?>[];
    Future<http.Response> handler(http.Request req) async {
      methods.add(req.method);
      bodies.add(req.body);
      if (req.body.isNotEmpty && req.method == 'POST') {
        return http.Response('', 302, headers: {'location': 'http://allowed.example/final'});
      }
      return http.Response('done', 200);
    }

    final tool = HttpRequestTool(
      ssrf: guard((_) => [publicIp]),
      client: MockClient(handler),
    );
    final via302 = await tool.run({
      'url': 'http://allowed.example/post',
      'method': 'POST',
      'body': 'payload',
    }, ctx());
    expect(via302.isError, isFalse);
    expect(methods, ['POST', 'GET']);
    expect(bodies.first, 'payload');

    methods.clear();
    bodies.clear();
    final tool307 = HttpRequestTool(
      ssrf: guard((_) => [publicIp]),
      client: MockClient((req) async {
        methods.add(req.method);
        bodies.add(req.body);
        if (req.method == 'POST' && req.url.path == '/post') {
          return http.Response('', 307, headers: {'location': 'http://allowed.example/final'});
        }
        return http.Response('done', 200);
      }),
    );
    final via307 = await tool307.run({
      'url': 'http://allowed.example/post',
      'method': 'POST',
      'body': 'payload',
    }, ctx());
    expect(via307.isError, isFalse);
    expect(methods, ['POST', 'POST']);
    expect(bodies.last, 'payload');
  });

  test('200 tanpa redirect tetap jalan seperti biasa', () async {
    final tool = HttpRequestTool(
      ssrf: guard((_) => [publicIp]),
      client: MockClient((req) async => http.Response('plain', 200)),
    );
    final res = await tool.run({'url': 'http://allowed.example/x'}, ctx());
    expect(res.isError, isFalse);
    expect(res.content, contains('HTTP 200'));
    expect(res.content, contains('plain'));
  });
}
