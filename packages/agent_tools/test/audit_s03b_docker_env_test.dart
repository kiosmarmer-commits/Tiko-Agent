import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  // Penolakan terjadi sebelum docker dipanggil, jadi tes ini tidak
  // memerlukan docker. Pengiriman nilai via env proses butuh docker dan
  // sebaiknya diuji di CI yang memilikinya.
  for (final key in ['DOCKER_HOST', 'PATH', 'LD_PRELOAD', 'BAD KEY', 'A=B']) {
    test('nama environment "$key" ditolak', () async {
      final result = await DockerCodeExecutionProvider().execute(
        code: 'print(1)',
        language: ExecutionLanguage.python,
        config: CodeExecutionConfig(),
        environment: {key: 'nilai-rahasia'},
      );

      expect(result.success, isFalse);
      expect(result.error, contains(key));
      expect(result.error, isNot(contains('nilai-rahasia')));
    });
  }
}
