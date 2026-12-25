import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

void main() {
  test(
    'requireMtls tanpa TLS context menolak startup sebelum HTTP bind',
    () async {
      final server = HttpApiServer(
        onMessage: (_) async => 'ok',
        authToken: 'test-token',
        host: '127.0.0.1',
        port: 0,
        requireMtls: true,
      );

      try {
        await expectLater(server.start(), throwsStateError);
        // port=0 adalah nilai konfigurasi yang tetap terlihat bila tidak bind;
        // setelah bind, boundPort berubah menjadi port ephemeral non-zero.
        expect(server.boundPort, 0);
        expect(server.boundTlsPort, 0);
      } finally {
        await server.stop();
      }
    },
  );
}
