import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

/// Provider penghitung panggilan plan untuk uji resume tanpa plan ulang.
class _CountingPlanner implements LlmProvider {
  _CountingPlanner(this.onChat);
  final void Function(String system) onChat;
  @override
  String get id => 'test';
  @override
  Capabilities get capabilities => const Capabilities();
  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    onChat(req.messages.first.content);
    if (req.messages.first.content.startsWith('Buat rencana')) {
      yield const LlmTextDelta('1. langkah a\n2. langkah b');
    } else {
      yield const LlmTextDelta('balasan');
    }
  }
  @override
  Future<List<double>> embed(String text) async => const [];
}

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

  test('PLAN-EXEC-4: onStateChange dipanggil per langkah (durable persist)',
      () async {
    final snapshots = <PlanExecuteState>[];
    final orchestrator = PlanExecuteOrchestrator(
      llm: _ScriptedPlanner(),
      maxOutcomeChars: 50,
      loopFactory: () => (m, session) async => 'out',
    );
    await orchestrator.run(
      goal: 'perbaiki bug',
      session: Session(id: 's1', channel: 'cli', userKey: 'u1'),
      reply: (m, text) async {},
      onStateChange: snapshots.add,
    );
    expect(snapshots.length, 3); // setelah plan + 2 langkah
    expect(snapshots.first.nextStep, 0);
    expect(snapshots.last.isComplete, isTrue);
    expect(snapshots.last.completedOutcomes.length, 2);

    final roundtrip = PlanExecuteState.tryDecode(snapshots.last.encode());
    expect(roundtrip, isNotNull);
    expect(roundtrip!.steps.length, 2);
    expect(roundtrip.nextStep, 2);
  });

  test('PLAN-EXEC-5: resume melanjutkan dari nextStep tanpa plan ulang',
      () async {
    var planCalls = 0;
    final replies = <String>[];
    final provider = _CountingPlanner((m) {
      if (m.startsWith('Buat rencana')) planCalls++;
    });
    final orchestrator = PlanExecuteOrchestrator(
      llm: provider,
      maxOutcomeChars: 50,
      loopFactory: () => (m, session) async => 'lanjutan ${session.id}',
    );
    final resumed = PlanExecuteState(
      goal: 'perbaiki bug',
      steps: const ['periksa berkas', 'jalankan tes'],
      nextStep: 1,
      completedOutcomes: const ['Langkah 1: periksa berkas → selesai'],
    );
    final summary = await orchestrator.run(
      goal: resumed.goal,
      session: Session(id: 's1', channel: 'cli', userKey: 'u1'),
      reply: (m, text) async => replies.add(text),
      resumeState: resumed,
    );
    expect(planCalls, 0); // tidak plan ulang
    expect(replies, contains(contains('Melanjutkan plan')));
    expect(summary, contains('lanjutan s1/plan/2'));
    expect(summary, contains('Langkah 1: periksa berkas'));
  });

  test('PLAN-EXEC-6: resume state complete → ringkasan tanpa eksekusi',
      () async {
    final orchestrator = PlanExecuteOrchestrator(
      llm: _ScriptedPlanner(),
      loopFactory: () => (m, session) async => 'tidak boleh dijalankan',
    );
    final summary = await orchestrator.run(
      goal: 'perbaiki bug',
      session: Session(id: 's1', channel: 'cli', userKey: 'u1'),
      reply: (m, text) async {},
      resumeState: PlanExecuteState(
        goal: 'perbaiki bug',
        steps: const ['satu'],
        nextStep: 1,
        completedOutcomes: const ['Langkah 1: satu → ok'],
      ),
    );
    expect(summary, 'Langkah 1: satu → ok');
  });

  test('PLAN-EXEC-7: tryDecode state korup → null (fail-closed)', () {
    expect(PlanExecuteState.tryDecode('bukan json'), isNull);
    expect(PlanExecuteState.tryDecode('[1,2,3]'), isNull);
    expect(PlanExecuteState.tryDecode('{}'), isNotNull);
  });
}

class _EmptyPlanner extends _ScriptedPlanner {
  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    yield const LlmTextDelta('');
  }
}
