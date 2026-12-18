import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

class _RecordingProvider implements CodeExecutionProvider {
  Duration? capturedTimeout;

  @override
  String get name => 'recording';

  @override
  List<ExecutionLanguage> get supportedLanguages =>
      ExecutionLanguage.values;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<CodeExecutionResult> execute({
    required String code,
    required ExecutionLanguage language,
    required CodeExecutionConfig config,
    String? workingDirectory,
    Map<String, String>? environment,
    Duration? timeout,
  }) async {
    capturedTimeout = timeout;
    return const CodeExecutionResult(success: true, output: 'ok');
  }
}

ToolContext _ctx() {
  final session = Session(id: 's', channel: 'cli', userKey: 'u');
  return ToolContext(session: session, workspacePath: '.');
}

void main() {
  test('timeout argumen model di-clamp ke 300 detik', () async {
    final provider = _RecordingProvider();
    final tool = CodeExecutionTool(provider: provider);

    final res = await tool.run(
      {'code': 'print(1)', 'timeout': 999999},
      _ctx(),
    );

    expect(res.isError, isFalse);
    expect(provider.capturedTimeout, const Duration(seconds: 300));
  });

  test('timeout 0 dinaikkan ke 1 detik', () async {
    final provider = _RecordingProvider();
    final tool = CodeExecutionTool(provider: provider);

    final res = await tool.run(
      {'code': 'print(1)', 'timeout': 0},
      _ctx(),
    );

    expect(res.isError, isFalse);
    expect(provider.capturedTimeout, const Duration(seconds: 1));
  });

  test('proses yang hang dibunuh saat timeout (bukan orphan)', () async {
    final provider = LocalCodeExecutionProvider();
    final stopwatch = Stopwatch()..start();

    final result = await provider.execute(
      code: 'sleep 30',
      language: ExecutionLanguage.bash,
      config: const CodeExecutionConfig(),
      timeout: const Duration(seconds: 1),
    );
    stopwatch.stop();

    expect(result.success, isFalse);
    expect(result.exitCode, -1);
    expect(result.error, contains('timed out'));
    expect(stopwatch.elapsed.inSeconds, lessThan(10));
  });

  test('eksekusi normal tetap mengembalikan output (regresi helper)', () async {
    final provider = LocalCodeExecutionProvider();

    final result = await provider.execute(
      code: 'echo halo-tiko',
      language: ExecutionLanguage.bash,
      config: const CodeExecutionConfig(),
    );

    expect(result.success, isTrue);
    expect(result.output, contains('halo-tiko'));
  });
}
