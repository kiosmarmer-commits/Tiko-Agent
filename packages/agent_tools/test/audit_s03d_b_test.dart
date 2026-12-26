import 'package:agent_tools/src/mcp/http_client.dart';
import 'package:agent_tools/src/mcp/oauth_authcode.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  test('URL hasil discovery divalidasi', () {
    const server = 'https://mcp.example.com/mcp';
    bool safe(String url) => isSafeDiscoveredUrl(url, serverUrl: server);
    expect(safe('https://auth.example.com/token'), isTrue);
    for (final url in [
      'http://auth.example.com/token',
      'file:///etc/passwd',
      'https://127.0.0.1/token',
      'https://169.254.169.254/latest',
      'https://10.0.0.5/token',
      'https://user@auth.example.com/token',
    ]) {
      expect(safe(url), isFalse, reason: url);
    }
    expect(
      isSafeDiscoveredUrl(
        'http://127.0.0.1:9000/token',
        serverUrl: 'http://127.0.0.1:8000/mcp',
      ),
      isTrue,
    );
  });

  test('respons POST yang terlalu besar ditolak', () async {
    final client = BoundedHttpClient(
      MockClient((_) async => http.Response('x' * 100, 200)),
      maxBytes: 10,
    );
    await expectLater(
      client.post(Uri.parse('https://mcp.example.com')),
      throwsA(isA<http.ClientException>()),
    );
  });
}
