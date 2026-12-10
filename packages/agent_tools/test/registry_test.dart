import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  test('registerAll is atomic when a name collides inside the batch', () {
    final registry = ToolRegistry();
    final first = _TestTool('first');

    expect(
      () => registry.registerAll([first, _TestTool('duplicate'), _TestTool('duplicate')]),
      throwsStateError,
    );
    expect(registry.names, isEmpty);
  });

  test('registerAll is atomic when a name already exists in the registry', () {
    final registry = ToolRegistry()..register(_TestTool('existing'));

    expect(
      () => registry.registerAll([_TestTool('new_tool'), _TestTool('existing')]),
      throwsStateError,
    );
    expect(registry.names, ['existing']);
    expect(registry.get('new_tool'), isNull);
  });

  test('blank or untrimmed names are rejected before registration', () {
    final registry = ToolRegistry();
    expect(() => registry.register(_TestTool('')), throwsArgumentError);
    expect(() => registry.register(_TestTool(' padded ')), throwsArgumentError);
    expect(registry.names, isEmpty);
  });

  test('disabled tools are hidden from specs/all/names and denied by executor',
      () async {
    final registry = ToolRegistry()..register(_TestTool('secret_tool'));
    registry.disableTool('secret_tool');

    expect(registry.isDisabled('secret_tool'), isTrue);
    expect(registry.names, isEmpty);
    expect(registry.specs, isEmpty);
    expect(registry.all, isEmpty);
    expect(registry.disabledNames, {'secret_tool'});
    // get() tetap menemukan tool (validasi) — eksekusi yang ditolak.
    expect(registry.get('secret_tool'), isNotNull);

    final executor = RegistryToolExecutor(registry);
    final ctx = ToolContext(
      session: Session(id: 's1', channel: 'cli', userKey: 'u1'),
      workspacePath: '.',
    );
    final result = await executor.run(
      const ToolCall(id: 'c1', name: 'secret_tool', args: {}),
      ctx,
    );
    expect(result.isError, isTrue);
    expect(result.content, contains('Tool disabled'));

    registry.enableTool('secret_tool');
    expect(registry.isDisabled('secret_tool'), isFalse);
    expect(registry.names, ['secret_tool']);
  });

  test('setDisabledTools replaces the disabled set in one shot', () {
    final registry = ToolRegistry()
      ..register(_TestTool('a'))
      ..register(_TestTool('b'))
      ..setDisabledTools(['a', 'ghost_future_tool']);

    expect(registry.disabledNames, containsAll(['a', 'ghost_future_tool']));
    expect(registry.names, ['b']);
    // Nama tool yang belum terdaftar (MCP/script dimuat belakangan) tetap
    // disimpan sehingga toggle GUI persisten lintas startup.
    expect(registry.isDisabled('ghost_future_tool'), isTrue);
  });

  test('extraTools dipakai saat nama tidak ada di registry', () async {
    final registry = ToolRegistry()..register(_TestTool('known'));
    final extra = _TestTool('team_slot_read');
    final executor = RegistryToolExecutor(registry, extraTools: [extra]);
    final ctx = ToolContext(
      session: Session(id: 's1', channel: 'cli', userKey: 'u1'),
      workspacePath: '.',
    );

    final ok = await executor.run(
      const ToolCall(id: 'c1', name: 'team_slot_read', args: {'slot': 's'}),
      ctx,
    );
    expect(ok.isError, isFalse);
    expect(ok.content, 'ok');

    // Nama tabrakan: registry menang (tool terdaftar diprioritaskan).
    final dup = await executor.run(
      const ToolCall(id: 'c2', name: 'known', args: {}),
      ctx,
    );
    expect(dup.content, 'ok');

    // Nama tidak dikenal di keduanya → error seperti biasa.
    final unknown = await executor.run(
      const ToolCall(id: 'c3', name: 'hantu', args: {}),
      ctx,
    );
    expect(unknown.isError, isTrue);
    expect(unknown.content, contains('Unknown tool'));
  });

  test('extraTools error/timeout dieksekusi fail-closed', () async {
    final registry = ToolRegistry();
    final executor = RegistryToolExecutor(
      registry,
      extraTools: [_ThrowingTool('boom', timeoutSec: 1)],
    );
    final ctx = ToolContext(
      session: Session(id: 's1', channel: 'cli', userKey: 'u1'),
      workspacePath: '.',
    );
    final res = await executor.run(
      const ToolCall(id: 'c4', name: 'boom', args: {}),
      ctx,
    );
    expect(res.isError, isTrue);
    expect(res.content, contains('Tool error'));
  });
}

class _ThrowingTool implements Tool {
  _ThrowingTool(this.name, {this.timeoutSec = 30});
  final String name;
  final int timeoutSec;

  @override
  ToolSpec get spec => ToolSpec(
        name: name,
        description: 'test tool that throws',
        inputSchema: const {'type': 'object', 'properties': <String, dynamic>{}},
        timeoutSec: timeoutSec,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async =>
      throw StateError('meledak');
}

class _TestTool implements Tool {
  _TestTool(this.name);
  final String name;

  @override
  ToolSpec get spec => ToolSpec(
        name: name,
        description: 'test tool',
        inputSchema: const {'type': 'object', 'properties': <String, dynamic>{}},
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async =>
      const ToolResult(callId: '', content: 'ok');
}
