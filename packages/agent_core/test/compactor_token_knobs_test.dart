import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

AgentContext _ctxWithToolResults(List<(String, String)> named) {
  final messages = <ChatMessage>[
    const ChatMessage(role: 'user', content: 'kerjakan'),
  ];
  for (var i = 0; i < named.length; i++) {
    messages.add(
      ChatMessage(
        role: 'assistant',
        content: '',
        toolCalls: [ToolCall(id: 'c$i', name: named[i].$1, args: const {})],
      ),
    );
    messages.add(
      ChatMessage(
        role: 'tool',
        content: named[i].$2,
        toolCallId: 'c$i',
        name: named[i].$1,
      ),
    );
  }
  final session = Session(id: 's', channel: 'cli', userKey: 'u');
  return AgentContext(messages: messages, tools: const [], session: session);
}

Compactor _compactor({
  int maxToolResultChars = 100,
  Set<String> excludeTools = const {},
  int keepLastToolResults = 0,
  int clearAtLeastTokens = 0,
  int maxCompactionsPerWindow = 0,
  Duration? thrashWindow,
}) {
  return Compactor(
    maxToolResultChars: maxToolResultChars,
    excludeTools: excludeTools,
    keepLastToolResults: keepLastToolResults,
    clearAtLeastTokens: clearAtLeastTokens,
    maxCompactionsPerWindow: maxCompactionsPerWindow,
    thrashWindow: thrashWindow ?? const Duration(minutes: 5),
  );
}

void main() {
  test('R4 exclude_tools: hasil tool yang di-exclude tidak pernah di-prune',
      () {
    final big = 'x' * 500;
    final compactor = _compactor(
      excludeTools: {'decision_tool'},
      keepLastToolResults: 0,
    );
    final ctx = _ctxWithToolResults([
      ('decision_tool', big),
      ('read_file', big),
    ]);
    final out = compactor.pruneToolResults(ctx);
    final toolMsgs = out.messages.where((m) => m.role == 'tool').toList();
    expect(toolMsgs[0].content, big); // excluded — tetap panas
    expect(toolMsgs[1].content, startsWith('[pruned] tool_result'));
    expect(compactor.lastPrune!.pruneCount, 1);
  });

  test('R4 thrashing guard: kompresi otomatis berlebihan dalam jendela → skip',
      () async {
    final events = <CompactionEvent>[];
    final eventsCompactor = Compactor(
      maxCompactionsPerWindow: 2,
      onCompactionEvent: events.add,
    );

    ChatMessage msg(String s) => ChatMessage(role: 'user', content: s);
    List<ChatMessage> bigHistory() => [
          msg('a' * 40000),
          msg('b' * 40000),
          msg('c' * 40000),
          msg('d' * 40000),
          msg('e' * 40000),
          msg('f' * 40000),
          msg('g' * 40000),
          msg('h' * 40000),
        ];
    AgentContext ctx(List<ChatMessage> messages) => AgentContext(
          messages: messages,
          tools: const [],
          session: Session(id: 's', channel: 'cli', userKey: 'u'),
        );

    // Dua kompresi pertama lolos.
    await eventsCompactor.maybeCompact(ctx(bigHistory()));
    await eventsCompactor.maybeCompact(ctx(bigHistory()));
    expect(events, hasLength(2));
    expect(events.last.outcome, 'committed');

    // Kompresi ketiga dalam jendela → skipped oleh thrashing guard.
    final out = await eventsCompactor.maybeCompact(ctx(bigHistory()));
    expect(out.messages.length, 8);
    expect(events, hasLength(3));
    expect(events.last.outcome, 'skipped');
    expect(events.last.method, 'thrashing_guard');
  });

  test('R4 thrashing guard: /compact manual tidak dibatasi guard', () async {
    final events = <CompactionEvent>[];
    final compactor = Compactor(
      maxCompactionsPerWindow: 1,
      onCompactionEvent: events.add,
    );
    List<ChatMessage> bigHistory() => [
          for (var i = 0; i < 8; i++)
            ChatMessage(role: 'user', content: 'a' * 40000),
        ];
    for (var i = 0; i < 3; i++) {
      await compactor.maybeCompact(
        AgentContext(
          messages: bigHistory(),
          tools: const [],
          session: Session(id: 's', channel: 'cli', userKey: 'u'),
        ),
        force: true,
      );
    }
    expect(events.every((e) => e.outcome == 'committed'), isTrue);
  });

  test('R3 clear_at_least: penghematan di bawah knob → skipped', () async {
    final events = <CompactionEvent>[];
    final compactor = Compactor(
      maxSoftTokens: 100,
      thresholdRatio: 0.5,
      keepLastN: 2,
      clearAtLeastTokens: 100000, // mustahil dicapai
      onCompactionEvent: events.add,
    );
    final out = await compactor.maybeCompact(
      AgentContext(
        messages: [
          for (var i = 0; i < 8; i++)
            ChatMessage(role: 'user', content: 'a' * 400),
        ],
        tools: const [],
        session: Session(id: 's', channel: 'cli', userKey: 'u'),
      ),
    );
    expect(out.messages.length, 8);
    expect(events.last.outcome, 'skipped');
    expect(events.last.method, 'clear_at_least');
  });

  test('R6 post-compact recovery: path dari pesan dibuang di-re-inject',
      () async {
    final compactor = Compactor(
      maxSoftTokens: 100,
      thresholdRatio: 0.5,
      keepLastN: 2,
    );
    final out = await compactor.maybeCompact(
      AgentContext(
        messages: [
          const ChatMessage(
            role: 'user',
            content: 'Perbaiki bug di packages/agent_core/lib/src/compactor.dart',
          ),
          const ChatMessage(
            role: 'assistant',
            content: 'Saya cek juga apps/tiko/bin/tiko.dart dan README.md',
          ),
          for (var i = 0; i < 4; i++)
            ChatMessage(
              role: 'user',
              content: 'lanjut ${'x' * 400}',
            ),
        ],
        tools: const [],
        session: Session(id: 's', channel: 'cli', userKey: 'u'),
      ),
    );
    final summary = out.messages.first;
    expect(summary.role, 'system');
    expect(summary.content, contains('compactor.dart'));
    expect(summary.content, contains('tiko.dart'));
    final stats = compactor.lastCompaction!;
    expect(stats.recoveredPaths, contains('packages/agent_core/lib/src/compactor.dart'));
    expect(stats.recoveredPaths.length, lessThanOrEqualTo(5));
  });

  test('R5 nudge scaffolding: sekali per jendela N tool call, off by default',
      () {
    final compactor = _compactor();
    expect(compactor.consumeProgressNudge(20), isNull); // knob off

    final nudged = Compactor(nudgeAfterToolCalls: 10);
    expect(nudged.consumeProgressNudge(5), isNull); // belum mencapai ambang
    final first = nudged.consumeProgressNudge(10);
    expect(first, isNotNull);
    expect(first, contains('10 tool call'));
    expect(nudged.consumeProgressNudge(11), isNull); // jendela sama
    final second = nudged.consumeProgressNudge(21);
    expect(second, isNotNull); // jendela baru
    expect(second, contains('21 tool call'));
    // Turn baru: counter kembali 0 → reset, jendela dinudge ulang.
    expect(nudged.consumeProgressNudge(3), isNull);
    expect(nudged.consumeProgressNudge(12), isNotNull);
  });

  test('R6 recovery: tanpa path di pesan dibuang → summary polos', () async {
    final compactor = Compactor(
      maxSoftTokens: 100,
      thresholdRatio: 0.5,
      keepLastN: 2,
    );
    final out = await compactor.maybeCompact(
      AgentContext(
        messages: [
          const ChatMessage(role: 'user', content: 'halo tanpa path di sini'),
          for (var i = 0; i < 4; i++)
            ChatMessage(role: 'user', content: 'isi ${'y' * 400}'),
        ],
        tools: const [],
        session: Session(id: 's', channel: 'cli', userKey: 'u'),
      ),
    );
    expect(out.messages.first.content, isNot(contains('dipulihkan otomatis')));
    expect(compactor.lastCompaction!.recoveredPaths, isEmpty);
  });
}
