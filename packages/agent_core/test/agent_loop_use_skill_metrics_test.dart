import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart' show AllowAllGate;
import 'package:test/test.dart';

class _UseSkillProvider implements LlmProvider {
  int _turn = 0;

  @override
  String get id => 'mock-use-skill';

  @override
  Capabilities get capabilities =>
      const Capabilities(toolCalling: true, streaming: true, maxContext: 8192);

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    _turn++;
    if (_turn == 1) {
      yield LlmToolCall(
        ToolCall(
          id: 'call_us1',
          name: 'use_skill',
          args: {'slug': 'alfa'},
        ),
      );
      yield const LlmDone(finishReason: 'tool_calls');
    } else {
      yield const LlmTextDelta('Skill alfa dijalankan sesuai body.');
      yield const LlmDone();
    }
  }

  @override
  Future<List<double>> embed(String text) async => List.filled(8, 0.1);
}

class _Executor implements ToolExecutor {
  @override
  Future<ToolResult> run(ToolCall call, ToolContext ctx) async =>
      ToolResult(callId: call.id, content: '[Skill:alfa] BODY', durationMs: 1);
}

class _NoopMemory implements MemoryStore {
  @override
  dynamic noSuchMethod(Invocation invocation) async {}
}

AgentLoop _buildLoop(SkillRegistry registry) {
  return AgentLoop(
    router: Router(
      providers: {'mock-use-skill': _UseSkillProvider()},
      defaultProviderId: 'mock-use-skill',
    ),
    contextBuilder: ContextBuilder(skillRegistry: registry),
    skillRegistry: registry,
    compactor: Compactor(),
    gate: AllowAllGate(),
    executor: _Executor(),
    memory: _NoopMemory(),
    reply: (m, text) async {},
    workspacePath:
        Directory.systemTemp.createTempSync('use-skill-metrics').path,
  );
}

void main() {
  test('use_skill eksplisit tercatat di recordUse walau trigger tidak cocok',
      () async {
    final registry = SkillRegistry()
      ..register(Skill(
        slug: 'alfa',
        name: 'Alfa',
        description: 'skill alfa',
        body: 'BODY',
        triggers: const ['trigger-yang-tidak-akan-muncul'],
        status: SkillStatus.approved,
      ));
    final loop = _buildLoop(registry);
    await loop.handle(
      const InboundMessage(
        channel: 'cli',
        userKey: 'u1',
        sessionKey: 'cli:u1',
        text: 'tolong jalankan tugas khusus ini',
      ),
      Session(id: 's1', channel: 'cli', userKey: 'u1'),
    );
    expect(registry.get('alfa')!.uses, 1,
        reason: 'pemakaian via use_skill harus tercatat');
  });

  test('skill draft yang dimuat use_skill tidak tercatat (fail-closed)',
      () async {
    final registry = SkillRegistry()
      ..register(Skill(
        slug: 'draft',
        name: 'Draft',
        description: 'draft',
        body: 'BODY',
        triggers: const ['x'],
        status: SkillStatus.draft,
      ));
    final loop = _buildLoop(registry);
    await loop.handle(
      const InboundMessage(
        channel: 'cli',
        userKey: 'u1',
        sessionKey: 'cli:u1',
        text: 'tugas tanpa trigger draft',
      ),
      Session(id: 's2', channel: 'cli', userKey: 'u1'),
    );
    expect(registry.get('draft')!.uses, 0);
  });
}
