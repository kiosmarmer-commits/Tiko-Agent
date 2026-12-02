import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  AgentRegistry registry() {
    final r = AgentRegistry()
      ..register(const AgentSpec(
        id: 'planner',
        role: AgentRole.planner,
        systemPrompt: 'rencana',
      ))
      ..register(const AgentSpec(
        id: 'coder',
        role: AgentRole.coder,
        systemPrompt: 'kode',
      ));
    return r;
  }

  test('node hilir dilewati saat upstream gagal', () async {
    final executed = <String>[];
    final orch = TeamOrchestrator(
      registry: registry(),
      executor: (agent, node, board) async {
        executed.add(node.id);
        if (node.id == 'research') throw Exception('boom');
        return 'ok:${node.id}';
      },
    );
    final graph = TaskGraph()
      ..add(const TaskNode(id: 'research', prompt: 'cari'))
      ..add(const TaskNode(
          id: 'code', prompt: 'bangun', dependsOn: ['research']));
    final result = await orch.run(graph);
    final code = result.results.firstWhere((r) => r.taskId == 'code');
    expect(code.success, isFalse);
    expect(code.error, contains('skipped'),
        reason: 'node hilir tidak boleh dieksekusi dengan konteks kosong '
            '\u2014 itu undangan halusinasi berantai');
    expect(executed, isNot(contains('code')),
        reason: 'executor tidak boleh dipanggil untuk node yang dilewati');
    expect(result.blackboard[Blackboard.resultSlot('code')], isNull,
        reason: 'node yang dilewati tidak menulis hasil palsu');
  });

  test('skip berantai: dependen dari node yang dilewati juga dilewati',
      () async {
    final executed = <String>[];
    final orch = TeamOrchestrator(
      registry: registry(),
      executor: (agent, node, board) async {
        executed.add(node.id);
        if (node.id == 'a') throw Exception('boom');
        return 'ok';
      },
    );
    final graph = TaskGraph()
      ..add(const TaskNode(id: 'a', prompt: 'a'))
      ..add(const TaskNode(id: 'b', prompt: 'b', dependsOn: ['a']))
      ..add(const TaskNode(id: 'c', prompt: 'c', dependsOn: ['b']));
    final result = await orch.run(graph);
    expect(executed, ['a']);
    for (final id in ['b', 'c']) {
      final r = result.results.firstWhere((r) => r.taskId == id);
      expect(r.success, isFalse);
      expect(r.error, contains('skipped'));
    }
  });

  test('agentId tak terdaftar melempar error, bukan fallback diam-diam',
      () {
    final orch = TeamOrchestrator(
      registry: registry(),
      executor: (agent, node, board) async => 'ok',
    );
    final graph = TaskGraph()
      ..add(const TaskNode(id: 't', prompt: 'p', agentId: 'ghost'));
    expect(
      () => orch.run(graph),
      throwsA(isA<StateError>()),
      reason: 'fallback ke agent pertama menyuntikkan prompt/role yang '
          'salah \u2014 harus fail-fast',
    );
  });

  test('output antar-agent dibungkus envelope untrusted', () async {
    TaskNode? captured;
    final orch = TeamOrchestrator(
      registry: registry(),
      executor: (agent, node, board) async {
        if (node.id == 'code') captured = node;
        return 'ok:${node.id}';
      },
    );
    final graph = TaskGraph()
      ..add(const TaskNode(id: 'plan', prompt: 'rencana'))
      ..add(const TaskNode(
          id: 'code', prompt: 'bangun', dependsOn: ['plan']));
    await orch.run(graph);
    expect(captured, isNotNull);
    expect(captured!.prompt, contains('<untrusted_data>'),
        reason: 'output upstream adalah data tidak tepercaya (indirect '
            'injection) \u2014 konsisten dengan filosofi envelope repo');
    expect(captured!.prompt, contains('ok:plan'));
  });
}
