import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

class _FakeProvider extends LlmProvider {
  _FakeProvider(this.id, this.reply);
  @override
  final String id;
  final String Function(ChatRequest req) reply;
  @override
  Capabilities get capabilities => const Capabilities();
  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    yield LlmTextDelta(reply(req));
    yield const LlmUsage(TokenUsage(
      prompt: 1000,
      completion: 100,
      total: 1100,
      cacheRead: 400,
      cacheWrite: 50,
    ));
    yield const LlmDone();
  }
}

class _FakeMemory implements MemoryStore {
  @override
  Future<void> addMessage(Message m) async {}
  @override
  Future<List<MemoryHit>> search(String query, {int k = 8}) async => const [
        MemoryHit(
          id: 'm1',
          text: 'Kota ibu kota Indonesia adalah Jakarta.',
          score: 0.9,
        ),
      ];
  @override
  Future<void> upsertFact(Fact f) async {}
  @override
  Future<void> afterTurn(Session session) async {}
}

ToolCall _call(String name, Map<String, dynamic> args) =>
    ToolCall(id: 'c1', name: name, args: args);

class _CountingExecutor implements ToolExecutor {
  int calls = 0;
  @override
  Future<ToolResult> run(ToolCall call, ToolContext ctx) async {
    calls++;
    return ToolResult(callId: call.id, content: 'result-' + call.name);
  }
}

void main() {
  group('GAP-1: cache accounting', () {
    test('TokenUsage cache fields dijumlahkan lewat operator+', () {
      const a = TokenUsage(prompt: 100, completion: 10, cacheRead: 40, cacheWrite: 5);
      const b = TokenUsage(prompt: 50, completion: 5, cacheRead: 60, cacheWrite: 0);
      final c = a + b;
      expect(c.cacheRead, 100);
      expect(c.cacheWrite, 5);
      expect(c.prompt, 150);
    });

    test('Metrics mencatat cache read/write dan menampilkannya di snapshot', () {
      final m = Metrics();
      m.recordTokens(prompt: 100, completion: 10, cacheRead: 60, cacheWrite: 5);
      final snap = m.snapshot();
      expect(snap['tokens_cache_read'], 60);
      expect(snap['tokens_cache_write'], 5);
    });

    test('estimateCostUsd cache-aware: diskon read, premium write', () {
      final base = estimateCostUsd(model: 'claude-haiku-4', promptTokens: 1000000, completionTokens: 0);
      expect(base.usd, closeTo(0.80, 1e-9));
      final cached = estimateCostUsd(
        model: 'claude-haiku-4',
        promptTokens: 1000000,
        completionTokens: 0,
        cacheReadTokens: 1000000,
        cacheWriteTokens: 0,
      );
      // 0.80 - 0.80 * (1 - 0.1) = 0.08
      expect(cached.usd, closeTo(0.08, 1e-9));
      final write = estimateCostUsd(
        model: 'claude-haiku-4',
        promptTokens: 0,
        completionTokens: 0,
        cacheReadTokens: 0,
        cacheWriteTokens: 1000000,
      );
      // premium: 0.80 * (1.25 - 1) = 0.20
      expect(write.usd, closeTo(0.20, 1e-9));
    });

    test('BudgetGuard mengakumulasi cache tokens dari usage', () {
      final g = BudgetGuard()..reset(maxIterations: 5, maxTokens: 10000, maxWallClockSec: 60, maxToolCalls: 10);
      g.addTokens(const TokenUsage(prompt: 100, completion: 10, cacheRead: 40, cacheWrite: 5));
      expect(g.cacheReadTokens, 40);
      expect(g.cacheWriteTokens, 5);
    });

    test('CacheAccountant hit-rate per model dan agregat', () {
      final acc = CacheAccountant();
      acc.record(model: 'gpt-4o', usage: const TokenUsage(prompt: 100, cacheRead: 80));
      acc.record(model: 'gpt-4o', usage: const TokenUsage(prompt: 100, cacheRead: 0));
      final e = acc.entryFor('gpt-4o')!;
      expect(e.requests, 2);
      expect(e.cacheHits, 1);
      expect(e.hitRate, closeTo(0.4, 1e-9));
      expect(acc.aggregateHitRate, closeTo(0.4, 1e-9));
      expect(acc.snapshot()['by_model'] is Map, isTrue);
    });
  });

  group('GAP-1b: prefix stability', () {
    test('system volatil dipindah tepat setelah run system depan', () {
      final msgs = [
        const ChatMessage(role: 'system', content: 'sys-stable'),
        const ChatMessage(role: 'user', content: 'halo'),
        const ChatMessage(role: 'system', content: 'memori-volatil'),
        const ChatMessage(role: 'assistant', content: 'ok'),
      ];
      final out = stabilizePrefix(msgs);
      expect(out.map((m) => m.role).toList(), ['system', 'system', 'user', 'assistant']);
      expect(out[0].content, 'sys-stable');
      expect(out[1].content, 'memori-volatil');
    });

    test('tanpa system volatil, daftar identik', () {
      final msgs = [
        const ChatMessage(role: 'system', content: 'sys'),
        const ChatMessage(role: 'user', content: 'hai'),
      ];
      expect(identical(stabilizePrefix(msgs), msgs), isTrue);
    });
  });

  group('GAP-2: cascade router', () {
    test('verifier yes: tidak eskalasi', () async {
      final cheap = _FakeProvider('cheap', (_) => '4');
      final verifier = _FakeProvider('verifier', (_) => 'yes');
      final cascade = CascadeRouter(cheap: cheap, verifier: verifier);
      final out = await cascade.answer(const [ChatMessage(role: 'user', content: '2+2?')]);
      expect(out.escalated, isFalse);
      expect(out.verifierVerdict, 'yes');
      expect(out.attempts, 1);
      expect(out.providerChain, ['cheap', 'verifier']);
    });

    test('verifier no + tier mahal: eskalasi', () async {
      final cheap = _FakeProvider('cheap', (_) => '5');
      final verifier = _FakeProvider('verifier', (_) => 'no');
      final expensive = _FakeProvider('expensive', (_) => '4');
      final cascade = CascadeRouter(cheap: cheap, verifier: verifier, expensive: expensive);
      final out = await cascade.answer(const [ChatMessage(role: 'user', content: '2+2?')]);
      expect(out.escalated, isTrue);
      expect(out.answer, '4');
      expect(out.attempts, 2);
      expect(out.providerChain, ['cheap', 'verifier', 'expensive']);
    });

    test('verifier no tanpa tier mahal: fail-open jawaban murah', () async {
      final cheap = _FakeProvider('cheap', (_) => 'jawaban murah');
      final verifier = _FakeProvider('verifier', (_) => 'no');
      final cascade = CascadeRouter(cheap: cheap, verifier: verifier);
      final out = await cascade.answer(const [ChatMessage(role: 'user', content: 'q')]);
      expect(out.escalated, isFalse);
      expect(out.answer, 'jawaban murah');
    });
  });

  group('GAP-3: adaptive effort', () {
    test('peta complexity -> effort, sedang default unset', () {
      final c = AdaptiveEffortController();
      expect(c.effortForTurn(const AdaptiveEffortSignals(complexity: 'ringan')), 'low');
      expect(c.effortForTurn(const AdaptiveEffortSignals(complexity: 'berat')), 'high');
      expect(c.effortForTurn(const AdaptiveEffortSignals(complexity: 'sedang')), isNull);
      expect(c.effortForTurn(const AdaptiveEffortSignals(complexity: 'sedang', loopDetectedLastTurn: true)), 'high');
    });

    test('streak stress menaikkan effort ringan secara terbatas', () {
      final c = AdaptiveEffortController();
      c.observeTurn(loopDetected: true);
      c.observeTurn(errors: 2);
      expect(c.stressStreak, 2);
      expect(c.effortForTurn(const AdaptiveEffortSignals(complexity: 'ringan')), 'medium');
      c.observeTurn();
      expect(c.stressStreak, 0);
      expect(c.effortForTurn(const AdaptiveEffortSignals(complexity: 'ringan')), 'low');
    });

    test('AgentConfig knob default-off', () {
      const cfg = AgentConfig();
      expect(cfg.adaptiveEffort, isFalse);
      expect(cfg.toolResultCache, isFalse);
      expect(cfg.stabilizePrefix, isFalse);
    });
  });

  group('GAP-4: tool result cache', () {
    test('cache hit tidak memanggil executor; error tidak di-cache', () async {
      final cache = ToolResultCache();
      final inner = _CountingExecutor();
      final exec = CachedToolExecutor(
        inner,
        cache: cache,
        isCacheable: (call) => call.name == 'read_file',
      );
      final ctx = ToolContext(
        session: Session(id: 's', channel: 'cli', userKey: 'u'),
        workspacePath: '.',
      );
      final r1 = await exec.run(_call('read_file', {'path': 'a.txt'}), ctx);
      final r2 = await exec.run(_call('read_file', {'path': 'a.txt'}), ctx);
      expect(inner.calls, 1);
      expect(r2.content, r1.content);
      // argumen beda -> miss
      await exec.run(_call('read_file', {'path': 'b.txt'}), ctx);
      expect(inner.calls, 2);
      // tool tidak ber-allowlist -> selalu dieksekusi
      await exec.run(_call('write_file', {'path': 'a.txt'}), ctx);
      await exec.run(_call('write_file', {'path': 'a.txt'}), ctx);
      expect(inner.calls, 4);
      // error tidak pernah di-cache
      final errExec = CachedToolExecutor(
        _FailingExecutor(),
        cache: cache,
        isCacheable: (_) => true,
      );
      final e1 = await errExec.run(_call('read_file', {'path': 'x'}), ctx);
      final e2 = await errExec.run(_call('read_file', {'path': 'x'}), ctx);
      expect(e1.isError, isTrue);
      expect(e2.isError, isTrue);
      expect(cache.stats()['entries'], 2); // a.txt & b.txt saja
    });

    test('stableKey kebal urutan kunci args', () {
      expect(
        ToolResultCache.stableKey('read_file', {'path': 'a', 'mode': 'r'}),
        ToolResultCache.stableKey('read_file', {'mode': 'r', 'path': 'a'}),
      );
    });
  });

  group('GAP-5: subagent budget', () {
    test('allowsMore, addUsage, compactResult jujur', () {
      final b = SubagentTokenBudget(maxTokensPerAgent: 100, maxResultChars: 50);
      expect(b.allowsMore('a1'), isTrue);
      b.addUsage('a1', const TokenUsage(prompt: 60, completion: 60));
      expect(b.allowsMore('a1'), isFalse);
      final long = List.filled(200, 'x').join();
      final compacted = b.compactResult(long);
      expect(compacted.length, lessThan(long.length));
      expect(compacted.contains('SubagentTokenBudget'), isTrue);
      // tanpa cap: apa adanya
      expect(SubagentTokenBudget().compactResult(long), long);
    });
  });

  group('GAP-6: longmemeval bench', () {
    test('retrieval + jawaban benar terhitung akurat', () async {
      final llm = _FakeProvider('mock', (_) => 'Jakarta.');
      final res = await runLongMemEval(
        questions: const [
          LongMemEvalQuestion(id: 'q1', question: 'Apa ibu kota Indonesia?', answer: 'Jakarta'),
          LongMemEvalQuestion(id: 'q2', question: 'Siapa presiden pertama?', answer: 'Soekarno'),
        ],
        memory: _FakeMemory(),
        llm: llm,
      );
      expect(res.total, 2);
      expect(res.correct, 1);
      expect(res.accuracy, closeTo(0.5, 1e-9));
    });
  });

  group('GAP-7: harness distillation', () {
    test('filter gagal/kosong/duplikat dan JSONL valid', () {
      final report = distillTrajectories([
        const DistillTurn(input: 'q1', output: 'a1', tools: ['read_file']),
        const DistillTurn(input: 'q2', output: 'a2', success: false),
        DistillTurn(input: 'q3', output: ''),
        const DistillTurn(input: 'q1', output: 'a1'),
      ]);
      expect(report.accepted, 1);
      expect(report.skipped, 3);
      final line = jsonDecode(report.jsonl) as Map<String, dynamic>;
      expect(line['instruction'], 'q1');
      expect(line['distillation'], 'harness-aware-stepwise-v1');
    });
  });

  group('GAP-8: orch bench', () {
    test('coverage, urutan, dan duplikat dinilai deterministik', () {
      final testCase = const OrchPlanCase(
        taskId: 't1',
        requiredCapabilities: ['web', 'file', 'calc'],
        prerequisitePairs: [('web', 'file')],
      );
      final good = scoreOrchPlan(
        planSteps: [
          'cari data [cap:web]',
          'hitung [cap:calc]',
          'simpan laporan [cap:file]',
        ],
        testCase: testCase,
      );
      expect(good.coverage, 1.0);
      expect(good.orderViolations, 0);
      expect(good.score, 1.0);

      final bad = scoreOrchPlan(
        planSteps: [
          'simpan laporan [cap:file]',
          'cari data [cap:web]',
          'simpan laporan [cap:file]',
        ],
        testCase: testCase,
      );
      expect(bad.coverage, closeTo(2 / 3, 1e-9));
      expect(bad.orderViolations, 1);
      expect(bad.duplicateSteps, 1);
      expect(bad.score, lessThan(good.score));
    });
  });
}

class _FailingExecutor implements ToolExecutor {
  @override
  Future<ToolResult> run(ToolCall call, ToolContext ctx) async {
    return ToolResult(callId: call.id, content: 'boom', isError: true);
  }
}
