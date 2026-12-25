import 'dart:async';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:test/test.dart';

/// Executor pembungkus yang menghitung eksekusi per tool (untuk asersi
/// penolakan deterministik sebelum eksekusi).
class _CountingExecutor implements ToolExecutor {
  _CountingExecutor(this._inner);

  final ToolExecutor _inner;
  final Map<String, int> counts = {};

  @override
  Future<ToolResult> run(ToolCall call, ToolContext ctx) =>
      _inner.run(call, ctx).then((r) {
        counts[call.name] = (counts[call.name] ?? 0) + 1;
        return r;
      });
}

/// Provider skrip deterministik: selalu memanggil tool yang sama dengan
/// args yang sama (loopTrap) — untuk menguji S4 retry ganti kelas strategi.
class _ScriptedLoopProvider implements LlmProvider {
  final List<String> systemPromptsSeen = [];

  @override
  String get id => 'scripted';

  @override
  Capabilities get capabilities =>
      const Capabilities(toolCalling: true, streaming: false, maxContext: 8192);

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    systemPromptsSeen.add(
      req.messages.where((m) => m.role == 'system').map((m) => m.content).join(
          '\n---\n'),
    );
    yield const LlmToolCall(ToolCall(
      id: 'call_loop',
      name: 'datetime',
      args: {'tz': 'UTC'},
    ));
    yield const LlmDone(finishReason: 'tool_calls');
  }

  @override
  Future<List<double>> embed(String text) async => List.filled(8, 0.1);
}

Session _session() => Session(id: 's4', channel: 'cli', userKey: 'u1');

InboundMessage _msg(String text) => InboundMessage(
      channel: 'cli',
      userKey: 'u1',
      sessionKey: 'cli:u1',
      text: text,
    );

AgentLoop _loop(LlmProvider provider, List<String> replies,
        {int strategyRetryAttempts = 1,
        ToolExecutor? executor}) =>
    AgentLoop(
      router: Router(
        providers: {'scripted': provider},
        defaultProviderId: 'scripted',
      ),
      contextBuilder: ContextBuilder(),
      compactor: Compactor(enabled: false),
      gate: AllowAllGate(),
      executor: executor ?? MockToolExecutor(),
      memory: NoopMemory(),
      reply: (m, text) async => replies.add(text),
      config: AgentConfig(
        maxIterations: 8,
        maxToolCalls: 20,
        strategyRetryAttempts: strategyRetryAttempts,
      ),
    );

void main() {
  group('StrategyRetryController (unit)', () {
    test('attempts di-clamp 0..3 tanpa melempar', () {
      expect(StrategyRetryController(attempts: 9).maxChangeAttempts, 3);
      expect(StrategyRetryController(attempts: -2).maxChangeAttempts, 0);
      expect(StrategyRetryController(attempts: 0).maxChangeAttempts, 0);
    });

    test('satu signature hanya pernah diberi satu kesempatan', () {
      final c = StrategyRetryController(attempts: 3);
      final call = const ToolCall(
        id: 'x',
        name: 'datetime',
        args: {'tz': 'UTC'},
      );
      final sig = StrategyRetryController.callSignature(call);
      expect(c.shouldOfferChange(sig), isTrue);
      c.demandChange(sig);
      expect(c.shouldOfferChange(sig), isFalse);
      expect(c.shouldOfferChange('$sig-lain'), isTrue);
    });

    test('retry signature sama ditolak, signature lain lolos', () {
      final c = StrategyRetryController(attempts: 1);
      final call = const ToolCall(
        id: 'x',
        name: 'datetime',
        args: {'tz': 'UTC'},
      );
      c.demandChange(StrategyRetryController.callSignature(call));
      expect(c.rejectionFor(call), isNotNull);
      expect(
        c.rejectionFor(const ToolCall(id: 'y', name: 'calc', args: {})),
        isNull,
      );
      expect(c.rejectionFor(const ToolCall(id: 'z', name: 'datetime', args: {})),
          isNull);
    });

    test('reset memulihkan kuota dan penolakan antar-turn', () {
      final c = StrategyRetryController(attempts: 1);
      c.demandChange('sig-apa pun');
      c.reset();
      expect(c.used, 0);
      expect(c.requiredChangeSignature, isNull);
      expect(c.shouldOfferChange('sig-apa pun'), isTrue);
    });

    test('counter penolakan direset ketika signature loop berubah', () {
      final c = StrategyRetryController(attempts: 3);
      c.demandChange('sig-a');
      expect(c.registerRejectedRepeat(), isFalse);

      c.demandChange('sig-b');
      expect(c.registerRejectedRepeat(), isFalse);
      expect(c.registerRejectedRepeat(), isTrue);
    });

    test('attempts 0 = off: tidak pernah menawarkan perubahan', () {
      final c = StrategyRetryController(attempts: 0);
      expect(c.shouldOfferChange('sig-apa pun'), isFalse);
      expect(c.rejectionFor(const ToolCall(id: 'x', name: 'datetime', args: {})),
          isNull);
    });

    test('penolakan berulang ≥2x menuntut penghentian turn', () {
      final c = StrategyRetryController(attempts: 1);
      c.demandChange('sig-apa pun');
      expect(c.registerRejectedRepeat(), isFalse);
      expect(c.registerRejectedRepeat(), isTrue);
    });
  });

  group('S4 — loop dengan retry ganti kelas strategi (integrasi)', () {
    test('reprompt ganti-axis di-inject dan retry sama ditolak sebelum '
        'eksekusi, lalu turn berhenti loop_detected', () async {
      final provider = _ScriptedLoopProvider();
      final replies = <String>[];
      final executor = _CountingExecutor(MockToolExecutor());
      final loop = _loop(provider, replies, executor: executor);
      await loop.handle(_msg('loop test'), _session());

      expect(loop.lastTurnEndReason, 'loop_detected');
      // Instruksi ganti-axis pernah masuk system prompt.
      expect(
        provider.systemPromptsSeen
            .any((s) => s.contains('[RETRY STRATEGI]')),
        isTrue,
      );
      // Loop terdeteksi pada eksekusi ke-3 (tool+args sama ≥3×); call
      // berikutnya yang identik DITOLAK sebelum eksekusi — jadi persis
      // 3 eksekusi, bukan 4+.
      expect(executor.counts['datetime'], 3);
      // User tetap menerima pesan loop terdeteksi (fallback terakhir).
      expect(replies.last, contains('Loop terdeteksi'));
    });

    test('strategyRetryAttempts 0 mematikan fitur — perilaku lama',
        () async {
      final provider = _ScriptedLoopProvider();
      final replies = <String>[];
      final executor = _CountingExecutor(MockToolExecutor());
      final loop = _loop(provider, replies,
          strategyRetryAttempts: 0, executor: executor);
      await loop.handle(_msg('loop test'), _session());

      expect(loop.lastTurnEndReason, 'loop_detected');
      expect(
        provider.systemPromptsSeen.any((s) => s.contains('[RETRY STRATEGI]')),
        isFalse,
      );
    });
  });
}
