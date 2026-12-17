import 'dart:convert';
import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// Regresi debug live 2026-12-17 (docs/121): response text/* tanpa charset
/// membuat Dart memakai latin-1 — write transkrip ber-non-ASCII (em dash)
/// melempar, lalu error response yang memantulkan pesan itu ikut gagal
/// encode dan mematikan seluruh daemon (unhandled exception di isolate).
/// Fix: charset=utf-8 pada export/SSE, `_json` fail-open, pesan error dibatasi.
void main() {
  late HttpApiServer server;
  var exportShouldThrow = false;

  setUp(() async {
    exportShouldThrow = false;
    server = HttpApiServer(
      onMessage: (msg) async => 'ok',
      authToken: 'manager-token-0123456789abcdef',
      port: 0,
      exportSession: (id, format) async {
        if (exportShouldThrow) {
          throw StateError('# transkrip — em dash 📰 bocor ke pesan error');
        }
        return {
          'content': '# Sesi $id\n\n## User\n\nhitung — selesai\n',
          'format': format,
        };
      },
    );
    await server.start();
  });

  tearDown(() async {
    await server.stop();
  });

  Future<(int, String)> get(String path) async {
    final client = HttpClient();
    final req = await client.getUrl(
      Uri.parse('http://127.0.0.1:${server.boundPort}$path'),
    );
    req.headers.set('authorization', 'Bearer manager-token-0123456789abcdef');
    final resp = await req.close();
    final body = await resp.transform(utf8.decoder).join();
    client.close();
    return (resp.statusCode, body);
  }

  test('export md dengan em dash → 200 + charset utf-8 + isi utuh', () async {
    final (status, body) = await get('/v1/sessions/s1/export');
    expect(status, 200);
    expect(body, contains('hitung — selesai'));
  });

  test(
    'export yang melempar → error JSON terkirim (dibatasi), daemon tetap hidup',
    () async {
      exportShouldThrow = true;
      final (status, body) = await get('/v1/sessions/s1/export');
      expect(status, 500);
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      expect(decoded['ok'], false);
      expect(decoded['code'], 'server');
      expect((decoded['error'] as String).length, lessThan(510));

      // Server masih hidup untuk request berikutnya.
      exportShouldThrow = false;
      final (status2, body2) = await get('/v1/sessions/s1/export');
      expect(status2, 200);
      expect(body2, contains('hitung — selesai'));
    },
  );
}
