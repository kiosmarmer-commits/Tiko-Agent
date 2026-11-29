import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// P0.1 (audit 2026-11-29 §Fase-A1): replay routine TIDAK BOLEH memanggil
/// `tool.run` mentah. Setiap langkah wajib melewati jalur policy sesi
/// (PermissionGate + Tirith + approval broker + executor produksi) yang
/// hanya terdaftar selama turn chat hidup; di luar itu replay gagal
/// fail-closed.
void main() {
  late Directory temp;
  late TikoRuntime runtime;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko_routine_policy_');
    final config = File('${temp.path}/agent.yaml');
    await config.writeAsString('''
providers:
  chat:
    mock:
      type: mock
      scenario: single_tool
routine:
  enabled: true
''');
    runtime = await TikoRuntime.create(configPath: config.path);
  });

  tearDown(() async {
    await runtime.events.close();
    await temp.delete(recursive: true);
  });

  ToolContext ctxOf(String sessionId) => ToolContext(
        session: Session(id: sessionId, channel: 'test', userKey: 'u'),
        workspacePath: temp.path,
      );

  test('ROUTINE-POLICY-1: replay di luar turn chat ditolak fail-closed',
      () async {
    final tool = runtime.registry.get('routine');
    expect(tool, isNotNull);

    // Seed resep via alur resmi: rekam satu langkah (datetime) dari turn
    // chat mock, lalu simpan sebagai resep.
    final start = await tool!.run(
      {'action': 'record_start', 'session': 's-replay-1'},
      ctxOf('s-replay-1'),
    );
    expect(start.isError, isFalse);
    final turn = await runtime.chatWithStatus(
      'jam berapa sekarang?',
      sessionId: 's-replay-1',
      channel: 'test',
    );
    expect(turn.success, isTrue);
    final stop = await tool.run(
      {'action': 'record_stop', 'session': 's-replay-1', 'name': 'resep-jam'},
      ctxOf('s-replay-1'),
    );
    expect(stop.isError, isFalse, reason: stop.content);

    // Turn sudah selesai — jalur policy sesi sudah dibongkar; replay
    // harus ditolak, bukan mengeksekusi langkah secara mentah.
    final result = await tool.run(
      {'action': 'run', 'name': 'resep-jam'},
      ctxOf('s-replay-1'),
    );
    expect(result.isError, isTrue);
    expect(result.content, contains('fail-closed'));
    expect(result.content, contains('jalur policy sesi tidak tersedia'));
  });

  test('ROUTINE-POLICY-2: turn chat tetap sehat setelah refactor jalur policy',
      () async {
    final gateChecks = <String>[];
    final result = await runtime.chatWithStatus(
      'jam berapa sekarang?',
      sessionId: 's-replay-2',
      channel: 'test',
      gateOverride: _RecordingGate(const _AllowAllGate(), gateChecks),
    );
    expect(result.success, isTrue);
    expect(gateChecks, contains('datetime'));
  });
}

class _AllowAllGate implements PermissionGate {
  const _AllowAllGate();

  @override
  Future<PermissionResult> check(ToolCall call, Session session) async =>
      const PermissionResult(PermissionVerdict.allowed);
}

class _RecordingGate implements PermissionGate {
  _RecordingGate(this._inner, this.log);

  final PermissionGate _inner;
  final List<String> log;

  @override
  Future<PermissionResult> check(ToolCall call, Session session) async {
    log.add(call.name);
    return _inner.check(call, session);
  }
}
