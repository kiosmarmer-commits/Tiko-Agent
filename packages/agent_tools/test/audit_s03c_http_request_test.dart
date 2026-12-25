import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

class _Ssrf extends SsrfGuard {
  _Ssrf({super.maxBytes});

  @override
  Future<String?> checkUrl(String url) async => null;
}

class _Client extends http.BaseClient {
  _Client(this.handler);

  final http.StreamedResponse Function(http.BaseRequest) handler;
  final seen = <String, List<String>>{};

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    seen[request.url.toString()] =
        request.headers.keys.map((k) => k.toLowerCase()).toList();
    return handler(request);
  }
}

http.StreamedResponse _redirect(String to) =>
    http.StreamedResponse(const Stream.empty(), 302, headers: {'location': to});

void main() {
  final ctx = ToolContext(
    session: Session(id: 's', channel: 'cli', userKey: 'u'),
    workspacePath: '.',
  );
  const secret = {'Authorization': 'Bearer x', 'Cookie': 'a=b'};

  test('redirect lintas origin membuang header sensitif', () async {
    final client = _Client((r) => r.url.host == 'a.example'
        ? _redirect('https://b.example/y')
        : http.StreamedResponse(Stream.value([111, 107]), 200));
    final tool = HttpRequestTool(client: client, ssrf: _Ssrf());
    final r = await tool.run(
        {'url': 'https://a.example/x', 'headers': secret}, ctx);

    expect(r.isError, isFalse);
    expect(client.seen['https://a.example/x'], contains('authorization'));
    expect(client.seen['https://b.example/y'],
        isNot(anyOf(contains('authorization'), contains('cookie'))));
  });

  test('redirect satu origin mempertahankan header', () async {
    final client = _Client((r) => r.url.path == '/s1'
        ? _redirect('/s2')
        : http.StreamedResponse(Stream.value([111, 107]), 200));
    final tool = HttpRequestTool(client: client, ssrf: _Ssrf());
    await tool.run({'url': 'https://a.example/s1', 'headers': secret}, ctx);

    expect(client.seen['https://a.example/s2'], contains('authorization'));
  });

  test('response melebihi maxBytes ditolak', () async {
    final client = _Client((r) => http.StreamedResponse(
        Stream.fromIterable([List.filled(40, 65), List.filled(40, 65)]), 200));
    final tool = HttpRequestTool(client: client, ssrf: _Ssrf(maxBytes: 64));
    final r = await tool.run({'url': 'https://a.example/big'}, ctx);

    expect(r.isError, isTrue);
    expect(r.content, contains('terlalu besar'));
  });
}
