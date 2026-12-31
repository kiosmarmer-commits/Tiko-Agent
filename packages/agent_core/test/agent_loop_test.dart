import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:test/test.dart';

void main() {
  late List<String> replies;
  late Session session;

  setUp(() {
    replies = [];
    session = Session(id: 'test-session', channel: 'cli', userKey: 'user1');
  });

  Future<void> runScenario(MockScenario scenario, String input) async {
    final mock = MockLlmProvider(scenario: scenario);
    final router = Router(providers: {'mock': mock}, defaultProviderId: 'mock');
    final loop = AgentLoop(
      router: router,
      contextBuilder: ContextBuilder(),
      compactor: Compactor(),
      gate: AllowAllGate(),
      executor: MockToolExecutor(),
      memory: NoopMemory(),
      reply: (m, text) async => replies.add(text),
      config: const AgentConfig(maxIterations: 8, maxToolCalls: 10),
    );
    final msg = InboundMessage(
      channel: 'cli',
      userKey: 'user1',
      sessionKey: 'cli:user1',
      text: input,
    );
    await loop.handle(msg, session);
  }

  test('scenario 1: plain text reply (no tools)', () async {
    await runScenario(MockScenario.plain, 'Halo');
    expect(replies, isNotEmpty);
    expect(replies.first, contains('mock agent'));
  });

  test('scenario 2: single tool call then final answer', () async {
    await runScenario(MockScenario.singleTool, 'berapa waktu sekarang?');
    expect(replies, isNotEmpty);
    expect(replies.first, contains('2026-11-04'));
  });

  test('scenario 3: multi-step tool calling', () async {
    await runScenario(MockScenario.multiTool, 'hitung 2+3 lalu waktu');
    expect(replies, isNotEmpty);
    expect(replies.first, contains('5'));
  });

  test('loop detector stops identical repeated tool calls', () async {
    await runScenario(MockScenario.loopTrap, 'loop test');
    expect(replies, isNotEmpty);
    expect(replies.first.toLowerCase(), contains('loop'));
  });

  test('only explicit user remember requests are promoted to trusted memory', () async {
    final memory = _RecordingMemory();
    final mock = MockLlmProvider(scenario: MockScenario.plain);
    final loop = AgentLoop(
      router: Router(providers: {'mock': mock}, defaultProviderId: 'mock'),
      contextBuilder: ContextBuilder(),
      compactor: Compactor(),
      gate: AllowAllGate(),
      executor: MockToolExecutor(),
      memory: memory,
      reply: (m, text) async => replies.add(text),
    );

    Future<void> send(String text) => loop.handle(
      InboundMessage(channel: 'cli', userKey: 'user1', sessionKey: 'cli:user1', text: text),
      session,
    );

    await send('Halo, apa kabar?');
    expect(memory.facts, isEmpty);
    await send('Tolong ingat saya lebih suka jawaban bahasa Indonesia.');
    expect(memory.facts, hasLength(1));
    expect(memory.facts.single.text, 'Saya lebih suka jawaban bahasa Indonesia.');
    expect(memory.facts.single.provenance, Provenance.user);
    expect(memory.facts.single.state, 'active');
  });

  test('save result requests store the final answer as a pending agent candidate',
      () async {
    final memory = _RecordingMemory();
    final mock = MockLlmProvider(scenario: MockScenario.plain);
    final loop = AgentLoop(
      router: Router(providers: {'mock': mock}, defaultProviderId: 'mock'),
      contextBuilder: ContextBuilder(),
      compactor: Compactor(),
      gate: AllowAllGate(),
      executor: MockToolExecutor(),
      memory: memory,
      reply: (m, text) async => replies.add(text),
    );

    await loop.handle(
      const InboundMessage(
        channel: 'cli',
        userKey: 'user1',
        sessionKey: 'cli:user1',
        text: 'Tolong cari informasi tentang Jepang dan simpan hasilnya.',
      ),
      session,
    );

    expect(memory.facts, hasLength(1));
    expect(memory.facts.single.text, replies.single);
    expect(memory.facts.single.text, isNot(contains('dicari dan disimpan')));
    expect(memory.facts.single.provenance, Provenance.agent);
    expect(memory.facts.single.state, 'pending');
  });

  test('loop exposes real tool telemetry for the learning loop', () async {
    final mock = MockLlmProvider(scenario: MockScenario.multiTool);
    final router = Router(providers: {'mock': mock}, defaultProviderId: 'mock');
    final loop = AgentLoop(
      router: router,
      contextBuilder: ContextBuilder(),
      compactor: Compactor(),
      gate: AllowAllGate(),
      executor: MockToolExecutor(),
      memory: NoopMemory(),
      reply: (m, text) async => replies.add(text),
      config: const AgentConfig(maxIterations: 8, maxToolCalls: 10),
    );
    await loop.handle(
      const InboundMessage(
        channel: 'cli',
        userKey: 'user1',
        sessionKey: 'cli:user1',
        text: 'hitung 2+3 lalu waktu',
      ),
      session,
    );

    expect(loop.lastToolCalls, isNotEmpty);
    expect(
      loop.lastToolCalls.map((t) => t.name),
      everyElement(isNot('_capability_id')),
    );
    expect(loop.lastToolCalls.every((t) => t.durationMs >= 0), isTrue);
    expect(loop.lastToolCalls.every((t) => !t.isError), isTrue);
    expect(loop.lastTokensUsed, greaterThanOrEqualTo(0));
  });

  test('tool telemetry args pass through the sanitizer', () async {
    final mock = MockLlmProvider(scenario: MockScenario.multiTool);
    final router = Router(providers: {'mock': mock}, defaultProviderId: 'mock');
    final loop = AgentLoop(
      router: router,
      contextBuilder: ContextBuilder(),
      compactor: Compactor(),
      gate: AllowAllGate(),
      executor: MockToolExecutor(),
      memory: NoopMemory(),
      reply: (m, text) async => replies.add(text),
      sanitizer: _RedactingSanitizer(),
      config: const AgentConfig(maxIterations: 8, maxToolCalls: 10),
    );
    await loop.handle(
      const InboundMessage(
        channel: 'cli',
        userKey: 'user1',
        sessionKey: 'cli:user1',
        text: 'hitung 2+3 lalu waktu',
      ),
      session,
    );

    expect(loop.lastToolCalls, isNotEmpty);
    expect(
      loop.lastToolCalls.every((t) => !t.args.toString().contains('secret')),
      isTrue,
    );
  });

  test('provider stream errors remain failures even when Done follows', () async {
    final provider = _ErrorProvider();
    final router = Router(providers: {'error': provider}, defaultProviderId: 'error');
    final loop = AgentLoop(
      router: router,
      contextBuilder: ContextBuilder(),
      compactor: Compactor(),
      gate: AllowAllGate(),
      executor: MockToolExecutor(),
      memory: NoopMemory(),
      reply: (m, text) async => replies.add(text),
      config: const AgentConfig(maxIterations: 2),
    );
    await loop.handle(
      const InboundMessage(channel: 'cli', userKey: 'u', sessionKey: 's', text: 'halo'),
      session,
    );
    expect(replies.single, contains('Provider gagal'));
    expect(replies.single, isNot(contains('provider offline')));
    expect(loop.lastTurnSucceeded, isFalse);
  });

  test('iteration exhaustion is not recorded as a successful skill use', () async {
    final mock = MockLlmProvider(scenario: MockScenario.singleTool);
    final registry = SkillRegistry();
    final skill = Skill(
      slug: 'waktu',
      name: 'waktu',
      description: 'gunakan datetime',
      body: 'jawab waktu',
      triggers: ['waktu'],
      status: SkillStatus.trial,
    );
    registry.register(skill);
    final loop = AgentLoop(
      router: Router(providers: {'mock': mock}, defaultProviderId: 'mock'),
      contextBuilder: ContextBuilder(skillRegistry: registry),
      compactor: Compactor(),
      gate: AllowAllGate(),
      executor: MockToolExecutor(),
      memory: NoopMemory(),
      reply: (m, text) async => replies.add(text),
      config: const AgentConfig(maxIterations: 1, maxToolCalls: 10),
      skillRegistry: registry,
    );
    await loop.handle(
      const InboundMessage(
        channel: 'cli', userKey: 'user1', sessionKey: 'cli:user1', text: 'waktu sekarang',
      ),
      session,
    );
    expect(skill.uses, 1);
    expect(skill.successes, 0);
    expect(replies, isEmpty);
  });

  test('loop meneruskan LLM aktif ke compactor sebagai peringkas', () async {
    final mock = MockLlmProvider(scenario: MockScenario.singleTool);
    CompactionStats? stats;
    final loop = AgentLoop(
      router: Router(providers: {'mock': mock}, defaultProviderId: 'mock'),
      contextBuilder: ContextBuilder(),
      compactor: Compactor(
        maxSoftTokens: 8,
        thresholdRatio: 0.5,
        keepLastN: 2,
        onCompaction: (s) => stats = s,
      ),
      gate: AllowAllGate(),
      executor: MockToolExecutor(),
      memory: NoopMemory(),
      reply: (m, text) async => replies.add(text),
      config: const AgentConfig(maxIterations: 3, maxToolCalls: 10),
    );
    await loop.handle(
      const InboundMessage(
        channel: 'cli',
        userKey: 'user1',
        sessionKey: 'cli:user1',
        text: 'waktu sekarang',
      ),
      session,
    );
    expect(stats, isNotNull);
    expect(stats!.compacted, isTrue);
    expect(stats!.usedLlm, isTrue);
    expect(replies, isNotEmpty);
  });
}

class _ErrorProvider implements LlmProvider {
  @override
  String get id => 'error';

  @override
  Capabilities get capabilities => const Capabilities(toolCalling: false);

  @override
  Stream<LlmEvent> chat(ChatRequest request) async* {
    yield const LlmError('provider offline');
    // Some transports still emit Done after an Error; the error must survive.
    yield const LlmDone();
  }

  @override
  Future<List<double>> embed(String text) async => const [];
}


class _RedactingSanitizer implements ContentSanitizer {
  @override
  String toolResult(ToolCall call, String content) => content;

  @override
  String output(String text) => text;

  @override
  Map<String, dynamic> sanitizeArgs(Map<String, dynamic> args) {
    final out = Map<String, dynamic>.of(args);
    for (final key in out.keys.toList()) {
      if (key.toLowerCase().contains('secret')) out[key] = '[REDACTED]';
    }
    return out;
  }
}

class _RecordingMemory implements MemoryStore {
  final List<Fact> facts = [];

  @override
  Future<void> addMessage(Message message) async {}

  @override
  Future<void> afterTurn(Session session) async {}

  @override
  Future<List<MemoryHit>> search(String query, {int k = 8}) async => const [];

  @override
  Future<void> upsertFact(Fact fact) async {
    facts.add(fact);
  }
}
