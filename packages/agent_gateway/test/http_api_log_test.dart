import 'dart:convert';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

void main() {
  group('apiErrorLogLine', () {
    test('format teks default tetap kompatibel', () {
      final line = HttpApiServer.apiErrorLogLine(
        'POST',
        '/v1/providers/config',
        400,
        'invalid_request',
      );
      expect(
        line,
        '[api:error] POST /v1/providers/config -> 400 invalid_request',
      );
    });

    test('format JSON menghasilkan JSON Lines dengan metadata saja', () {
      final line = HttpApiServer.apiErrorLogLine(
        'GET',
        '/v1/status',
        401,
        'unauthorized',
        json: true,
      );
      final m = jsonDecode(line) as Map<String, dynamic>;
      expect(m['event'], 'api_error');
      expect(m['method'], 'GET');
      expect(m['path'], '/v1/status');
      expect(m['status'], 401);
      expect(m['code'], 'unauthorized');
      expect(m['ts'], isA<String>());
      // Tidak boleh memuat body/secret.
      expect(m.containsKey('body'), isFalse);
      expect(m.containsKey('token'), isFalse);
    });
  });
}
