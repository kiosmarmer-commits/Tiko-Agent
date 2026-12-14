import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:test/test.dart';

/// docs/78 — injeksi instance cache hasil tool persisten milik host ke
/// AgentLoop: identitas instance dipertahankan, stats() terbaca host, dan
/// allowlist tetap gerbang tunggal apa yang boleh di-cache (fail-closed).
void main() {
  late List<String> replies;

  setUp(() {
    replies = [];
  });

  AgentLoop buildLoop({
    ToolResultCache? toolCacheInstance,
    bool Function(ToolCall call)? allowlist,
  }) {
    final mock = MockLlmProvider(scenario: MockScenario.singleTool);
    final router = Router(providers: {'mock': mock}, defaultProviderId: 'mock');
    return AgentLoop(
      router: router,
      contextBuilder: ContextBuilder(),
      compactor: Compactor(),
      gate: AllowAllGate(),
      executor: MockToolExecutor(),
      memory: NoopMemory(),
      reply: (m, text) async => replies.add(text),
      toolCacheInstance: toolCacheInstance,
      toolResultCacheAllowlist: allowlist,
    );
  }

  Future<void> runTurn(AgentLoop loop) async {
    final session =
        Session(id: 'test-session', channel: 'cli', userKey: 'user1');
    await loop.handle(
      InboundMessage(
        channel: 'cli',
        userKey: 'user1',
        sessionKey: 'cli:user1',
        text: 'berapa waktu sekarang?',
      ),
      session,
    );
  }

  test('instance host dipakai apa adanya (identitas sama)', () {
    final shared = ToolResultCache();
    final loop = buildLoop(toolCacheInstance: shared);
    expect(loop.toolResultCache, same(shared));
  });

  test('tanpa injeksi + knob off: null (perilaku lama)', () {
    final loop = buildLoop();
    expect(loop.toolResultCache, isNull);
  });

  test('cache lintas turn: hit tercatat pada instance host', () async {
    final shared = ToolResultCache();
    final allowlist = (ToolCall call) => call.name == 'datetime';

    final turn1 = buildLoop(
      toolCacheInstance: shared,
      allowlist: allowlist,
    );
    await runTurn(turn1);
    expect(shared.misses, 1);
    expect(shared.hits, 0);

    // Loop kedua (turn berikutnya) memakai instance yang sama — hasil
    // identik 'datetime' kini disajikan dari cache.
    final turn2 = buildLoop(
      toolCacheInstance: shared,
      allowlist: allowlist,
    );
    await runTurn(turn2);
    expect(shared.hits, 1);
    expect(shared.misses, 1);
    expect(shared.stats()['entries'], 1);
  });

  test('tanpa allowlist tidak ada yang di-cache (fail-closed)', () async {
    final shared = ToolResultCache();
    final loop = buildLoop(toolCacheInstance: shared);
    await runTurn(loop);
    expect(shared.stats(), {'entries': 0, 'hits': 0, 'misses': 0});
  });
}
