import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

/// P1.2 lanjutan (round-4): output riil per langkah ditangkap orchestrator
/// — handler dari loopFactory mengembalikan balasan langkah, outcomes
/// memuat potongan balasan itu (bukan placeholder `(selesai)`).
class _ScriptedPlanner implements LlmProvider {
  @override
  String get id => 'test';

  @override
  Capabilities get capabilities => const Capabilities();

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    final system = req.messages.first.content;
    if (system.startsWith('Buat rencana')) {
      yield const LlmTextDelta('1. periksa berkas\n2. jalankan tes');
    } else {
      yield const LlmTextDelta('balasan langkah');
    }
  }

  @override
  Future<List<double>> embed(String text) async => const [];
}

void main() {
  test('PLAN-EXEC-1: outcomes memuat balasan riil per langkah', () async {
    final replies = <String>[];
    final orchestrator = PlanExecuteOrchestrator(
      llm: _ScriptedPlanner(),
      maxOutcomeChars: 50,
      loopFactory: () => (m, session) async {
        final reply = 'output riil langkah ${session.id}';
        replies.add(reply);
        return reply;
      },
    );
    final summary = await orchestrator.run(
      goal: 'perbaiki bug',
      session: Session(id: 's1', channel: 'cli', userKey: 'u1'),
      reply: (m, text) async => replies.add(text),
    );
    expect(summary, contains('output riil langkah s1/plan/1'));
    expect(summary, contains('output riil langkah s1/plan/2'));
    expect(summary, isNot(contains('(selesai)')));
    expect(replies, contains(contains('Rencana:')));
  });

  test('PLAN-EXEC-2: balasan panjang dipotong + langkah gagal tidak melempar',
      () async {
    final orchestrator = PlanExecuteOrchestrator(
      llm: _ScriptedPlanner(),
      maxOutcomeChars: 10,
      loopFactory: () => (m, session) async {
        if (session.id.endsWith('/plan/1')) {
          return 'x' * 100;
        }
        throw StateError('boom');
      },
    );
    final summary = await orchestrator.run(
      goal: 'tugas',
      session: Session(id: 's1', channel: 'cli', userKey: 'u1'),
      reply: (m, text) async {},
    );
    expect(summary, contains('Langkah 1: periksa berkas → xxxxxxxxxx…'));
    expect(summary, contains('(langkah g…'));
  });

  test('PLAN-EXEC-3: rencana kosong → jawaban jujur tanpa langkah', () async {
    final orchestrator = PlanExecuteOrchestrator(
      llm: _EmptyPlanner(),
      loopFactory: () => (m, session) async => 'x',
    );
    final summary = await orchestrator.run(
      goal: 'tugas',
      session: Session(id: 's1', channel: 'cli', userKey: 'u1'),
      reply: (m, text) async {},
    );
    expect(summary, '');
  });
}

class _EmptyPlanner extends _ScriptedPlanner {
  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    yield const LlmTextDelta('');
  }
}
