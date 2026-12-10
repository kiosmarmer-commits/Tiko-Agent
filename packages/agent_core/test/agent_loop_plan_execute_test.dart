import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:test/test.dart';

/// Planner murah deterministik: selalu mengembalikan rencana bernomor.
class _PlanProvider implements LlmProvider {
  @override
  String get id => 'planner-mock';

  @override
  Capabilities get capabilities =>
      const Capabilities(toolCalling: false, streaming: true, maxContext: 8192);

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    yield const LlmTextDelta('1. periksa waktu\n2. hitung ekspresi');
    yield const LlmUsage(TokenUsage(prompt: 10, completion: 10, total: 20));
    yield const LlmDone();
  }

  @override
  Future<List<double>> embed(String text) async => List.filled(8, 0.1);
}

void main() {
  late List<String> replies;
  late Session session;

  setUp(() {
    replies = [];
    session = Session(id: 'test-session', channel: 'cli', userKey: 'user1');
  });

  Future<AgentLoop> buildLoop({
    required bool planThenExecute,
    LlmProvider? synthLlm,
  }) async {
    final mock = MockLlmProvider(scenario: MockScenario.singleTool);
    return AgentLoop(
      router: Router(providers: {'mock': mock}, defaultProviderId: 'mock'),
      contextBuilder: ContextBuilder(),
      compactor: Compactor(),
      gate: AllowAllGate(),
      executor: MockToolExecutor(),
      memory: NoopMemory(),
      reply: (m, text) async => replies.add(text),
      config: AgentConfig(
        maxIterations: 8,
        maxToolCalls: 10,
        planThenExecute: planThenExecute,
      ),
      synthLlm: synthLlm,
    );
  }

  Future<void> handle(AgentLoop loop, String input) => loop.handle(
        InboundMessage(
          channel: 'cli',
          userKey: 'user1',
          sessionKey: 'cli:user1',
          text: input,
        ),
        session,
      );

  test('planThenExecute off (default): tidak ada panggilan planner', () async {
    final loop = await buildLoop(planThenExecute: false);
    await handle(loop, 'berapa waktu sekarang?');
    expect(replies, isNotEmpty);
    expect(loop.lastPlan, isNull);
  });

  test('planThenExecute on: scaffold rencana masuk konteks turn ber-tool',
      () async {
    final loop = await buildLoop(
      planThenExecute: true,
      synthLlm: _PlanProvider(),
    );
    await handle(loop, 'berapa waktu sekarang?');
    expect(replies, isNotEmpty);
    expect(replies.first, contains('2026-11-04'));
    final plan = loop.lastPlan;
    expect(plan, isNotNull);
    expect(plan, startsWith('[RENCANA]'));
    expect(plan, contains('1. periksa waktu'));
    expect(plan, contains('2. hitung ekspresi'));
  });

  test('planner gagal → fail-open: turn tetap berhasil tanpa rencana',
      () async {
    final loop = AgentLoop(
      router: Router(
        providers: {
          'mock': MockLlmProvider(scenario: MockScenario.singleTool),
        },
        defaultProviderId: 'mock',
      ),
      contextBuilder: ContextBuilder(),
      compactor: Compactor(),
      gate: AllowAllGate(),
      executor: MockToolExecutor(),
      memory: NoopMemory(),
      reply: (m, text) async => replies.add(text),
      config: const AgentConfig(planThenExecute: true),
      synthLlm: _BrokenProvider(),
    );
    await handle(loop, 'berapa waktu sekarang?');
    expect(replies, isNotEmpty);
    expect(replies.first, contains('2026-11-04'));
    expect(loop.lastPlan, isNull);
  });
}

class _BrokenProvider implements LlmProvider {
  @override
  String get id => 'broken-planner';

  @override
  Capabilities get capabilities =>
      const Capabilities(toolCalling: false, streaming: true, maxContext: 8192);

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    throw StateError('planner mati');
  }

  @override
  Future<List<double>> embed(String text) async => List.filled(8, 0.1);
}
