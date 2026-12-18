import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// Static file serving (webRoot): path traversal via double-encoding
/// (`%252e%252e` → `..` setelah decode kedua) wajib ditolak fail-closed.
void main() {
  late Directory webRoot;
  late Directory parent;
  late HttpApiServer server;

  setUp(() async {
    parent = Directory.systemTemp.createTempSync('static_traverse_');
    webRoot = Directory('${parent.path}/web')..createSync();
    File('${webRoot.path}/index.html').writeAsStringSync('<html>ui</html>');
    Directory('${webRoot.path}/sub').createSync();
    File('${webRoot.path}/sub/app.js').writeAsStringSync('console.log(1)');
    // File rahasia DI LUAR webRoot — target traversal.
    File('${parent.path}/secret.txt').writeAsStringSync('TOPSECRET');
    server = HttpApiServer(
      onMessage: (_) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      webRoot: webRoot.path,
    );
    await server.start();
  });

  tearDown(() async {
    await server.stop();
    parent.deleteSync(recursive: true);
  });

  Future<(int, String)> get(String rawPath) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('http://127.0.0.1:${server.boundPort}$rawPath');
      final request = await client.openUrl('GET', uri);
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      return (response.statusCode, body);
    } finally {
      client.close(force: true);
    }
  }

  test('aset legit tetap tersaji', () async {
    final (status, body) = await get('/index.html');
    expect(status, 200);
    expect(body, contains('ui'));
    final (subStatus, subBody) = await get('/sub/app.js');
    expect(subStatus, 200);
    expect(subBody, contains('console.log'));
  });

  test('traversal double-encode ditolak (regresi)', () async {
    // %252e%252e%252f → Uri.path decode-1: %2e%2e%2f → decodeComponent: ../
    final (status, body) = await get('/%252e%252e%252fsecret.txt');
    expect(status, isNot(200), reason: 'traversal tidak boleh tersaji');
    expect(body, isNot(contains('TOPSECRET')));
  });

  test('traversal ter-encode tunggal tetap ditolak', () async {
    final (status, body) = await get('/..%2fsecret.txt');
    expect(status, isNot(200));
    expect(body, isNot(contains('TOPSECRET')));
  });

  test('traversal literal tetap ditolak', () async {
    final (status, body) = await get('/../secret.txt');
    expect(status, isNot(200));
    expect(body, isNot(contains('TOPSECRET')));
  });

  test('backslash ter-encode ditolak', () async {
    final (status, body) = await get('/%5c..%5csecret.txt');
    expect(status, isNot(200));
    expect(body, isNot(contains('TOPSECRET')));
  });
}
