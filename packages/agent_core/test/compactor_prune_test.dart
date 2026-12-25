import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

AgentContext _ctxWithToolResults(List<String> contents) {
  final messages = <ChatMessage>[
    const ChatMessage(role: 'user', content: 'kerjakan'),
  ];
  for (var i = 0; i < contents.length; i++) {
    messages.add(
      ChatMessage(
        role: 'assistant',
        content: '',
        toolCalls: [ToolCall(id: 'c$i', name: 'read_file', args: const {})],
      ),
    );
    messages.add(
      ChatMessage(
        role: 'tool',
        content: contents[i],
        toolCallId: 'c$i',
        name: 'read_file',
      ),
    );
  }
  final session = Session(id: 's', channel: 'cli', userKey: 'u');
  return AgentContext(messages: messages, tools: const [], session: session);
}

void main() {
  test('prune mengganti hasil tool besar (kecuali keep-last) dengan stub', () {
    final compactor = Compactor(maxToolResultChars: 100);
    final big = 'x' * 500;
    final ctx = _ctxWithToolResults([big, big, big, 'kecil']);
    final out = compactor.pruneToolResults(ctx);

    final toolMsgs = out.messages.where((m) => m.role == 'tool').toList();
    expect(toolMsgs, hasLength(4));
    // Dua hasil terakhir tetap panas.
    expect(toolMsgs[2].content, big);
    expect(toolMsgs[3].content, 'kecil');
    // Hasil lama jadi stub + bisa di-recall.
    expect(toolMsgs[0].content, startsWith('[pruned] tool_result'));
    expect(toolMsgs[1].content, startsWith('[pruned] tool_result'));
    final stats = compactor.lastPrune!;
    expect(stats.pruned, isTrue);
    expect(stats.pruneCount, 2);
    expect(stats.charsAfter, lessThan(stats.charsBefore));
  });

  test('konten asli hasil prune bisa di-recall lewat key stub', () {
    final compactor = Compactor(maxToolResultChars: 10);
    final ctx = _ctxWithToolResults(['a' * 200, 'b' * 200, 'c' * 200]);
    final out = compactor.pruneToolResults(ctx);
    final stub =
        out.messages.firstWhere((m) => m.content.startsWith('[pruned]'));
    final key = RegExp(r'\(prune-(\d+),').firstMatch(stub.content)!.group(1)!;
    expect(compactor.recallToolResult('prune-$key'), 'a' * 200);
  });

  test('hasil tool yang masih panas tidak pernah di-prune', () {
    final compactor = Compactor(maxToolResultChars: 100);
    final ctx = _ctxWithToolResults(['x' * 500, 'y' * 500]);
    final out = compactor.pruneToolResults(ctx);
    expect(compactor.lastPrune, isNull);
    // keepLastToolResults default 2 → keduanya masih panas.
    for (final m in out.messages.where((m) => m.role == 'tool')) {
      expect(m.content, isNot(startsWith('[pruned]')));
    }
  });

  test('prune tidak berlaku dua kali pada stub yang sudah ada', () {
    final compactor = Compactor(maxToolResultChars: 10);
    final ctx = _ctxWithToolResults(['a' * 200, 'b' * 200, 'c' * 200]);
    final once = compactor.pruneToolResults(ctx);
    final count1 =
        once.messages.where((m) => m.content.startsWith('[pruned]')).length;
    expect(count1, greaterThan(0));
    final twice = compactor.pruneToolResults(once);
    final count2 =
        twice.messages.where((m) => m.content.startsWith('[pruned]')).length;
    expect(count2, count1);
  });

  test('arsip LRU membatasi jumlah entri recall', () {
    final compactor = Compactor(
      maxToolResultChars: 10,
      maxArchivedToolResults: 3,
    );
    for (var round = 0; round < 5; round++) {
      final ctx = _ctxWithToolResults(List.filled(3, '${round}a' * 200));
      compactor.pruneToolResults(ctx);
    }
    expect(compactor.archivedToolResultKeys.length, 3);
  });

  test('batas arsip negatif dinormalisasi menjadi nol dan prune aman', () {
    final compactor = Compactor(
      maxToolResultChars: 10,
      keepLastToolResults: 0,
      maxArchivedToolResults: -1,
    );
    expect(compactor.maxArchivedToolResults, 0);

    final ctx = _ctxWithToolResults(['a' * 200, 'b' * 200, 'c' * 200]);
    final out = compactor.pruneToolResults(ctx);
    expect(
      out.messages.any((m) => m.content.startsWith('[pruned] tool_result')),
      isTrue,
    );
    expect(compactor.archivedToolResultKeys, isEmpty);
  });

  test('disable lewat flag mematikan prune', () {
    final compactor = Compactor(
      maxToolResultChars: 10,
      pruneToolResultsEnabled: false,
    );
    final ctx = _ctxWithToolResults(['a' * 200, 'b' * 200, 'c' * 200]);
    final out = compactor.pruneToolResults(ctx);
    expect(compactor.lastPrune, isNull);
    expect(out.messages.any((m) => m.content.startsWith('[pruned]')), isFalse);
  });


void _appendToolResult(
  List<ChatMessage> messages,
  String name,
  int seq,
  String content,
) {
  messages.add(
    ChatMessage(
      role: 'assistant',
      content: '',
      toolCalls: [ToolCall(id: 'c$seq', name: name, args: const {})],
    ),
  );
  messages.add(
    ChatMessage(role: 'tool', content: content, toolCallId: 'c$seq', name: name),
  );
}

  test('keepLastPerTool: hasil tool lama tetap panas sesuai kuota per nama',
      () {
    final big = 'x' * 500;
    final messages = <ChatMessage>[
      const ChatMessage(role: 'user', content: 'kerjakan'),
    ];
    // read_file lama (index ke-0) digeser 4 hasil tool lain.
    _appendToolResult(messages, 'read_file', 0, big);
    _appendToolResult(messages, 'search', 1, big);
    _appendToolResult(messages, 'search', 2, big);
    _appendToolResult(messages, 'search', 3, big);
    _appendToolResult(messages, 'search', 4, big);
    final ctx = AgentContext(
      messages: messages,
      tools: const [],
      session: Session(id: 's', channel: 'cli', userKey: 'u'),
    );

    // Tanpa kuota per tool: read_file lama sudah dingin (di luar global 2).
    final plain = Compactor(maxToolResultChars: 100, keepLastToolResults: 2)
        .pruneToolResults(ctx);
    final plainMsgs = plain.messages.where((m) => m.role == 'tool').toList();
    expect(plainMsgs[0].content, startsWith('[pruned] tool_result'));

    // Dengan kuota read_file=1: hasil read_file terakhir tetap panas.
    final perToolCompactor = Compactor(
      maxToolResultChars: 100,
      keepLastToolResults: 2,
      keepLastPerTool: const {'read_file': 1},
    );
    final perTool = perToolCompactor.pruneToolResults(ctx);
    final perToolMsgs =
        perTool.messages.where((m) => m.role == 'tool').toList();
    expect(perToolMsgs[0].content, big); // read_file lama tetap panas
    // search ke-1..2 dingin (kuota search ikut jendela global 2 dari ekor).
    expect(perToolMsgs[1].content, startsWith('[pruned] tool_result'));
    expect(perToolMsgs[2].content, startsWith('[pruned] tool_result'));
    expect(perToolMsgs[3].content, big);
    expect(perToolMsgs[4].content, big);
    expect(perToolCompactor.lastPrune!.prunedByTool, {'search': 2});
  });

  test('keepLastPerTool 0: hasil tool langsung dingin', () {
    final big = 'y' * 400;
    final messages = <ChatMessage>[
      const ChatMessage(role: 'user', content: 'kerjakan'),
    ];
    _appendToolResult(messages, 'noisy_tool', 0, big);
    _appendToolResult(messages, 'noisy_tool', 1, big);
    _appendToolResult(messages, 'noisy_tool', 2, big);
    final ctx = AgentContext(
      messages: messages,
      tools: const [],
      session: Session(id: 's', channel: 'cli', userKey: 'u'),
    );
    final compactor = Compactor(
      maxToolResultChars: 100,
      keepLastToolResults: 2,
      keepLastPerTool: const {'noisy_tool': 0},
    );
    final out = compactor.pruneToolResults(ctx);
    final toolMsgs = out.messages.where((m) => m.role == 'tool').toList();
    // Kuota 0 → semua hasil noisy_tool dingin (tidak ada jendela per-nama),
    // tapi hasil tool paling akhir secara global tetap dilindungi.
    expect(toolMsgs[0].content, startsWith('[pruned] tool_result'));
    expect(toolMsgs[1].content, startsWith('[pruned] tool_result'));
    expect(toolMsgs[2].content, big); // paling akhir global tetap panas
    expect(compactor.lastPrune!.prunedByTool, {'noisy_tool': 2});
  });

  test('map kosong (default) = off: perilaku global seragam tidak berubah',
      () {
    final compactor = Compactor(maxToolResultChars: 100);
    final big = 'x' * 500;
    final ctx = _ctxWithToolResults([big, big, big, 'kecil']);
    final out = compactor.pruneToolResults(ctx);
    final toolMsgs = out.messages.where((m) => m.role == 'tool').toList();
    expect(toolMsgs[2].content, big);
    expect(toolMsgs[3].content, 'kecil');
    expect(toolMsgs[0].content, startsWith('[pruned] tool_result'));
  });

  test('excludeTools tetap menang di atas kuota per tool 0', () {
    final big = 'z' * 400;
    final messages = <ChatMessage>[
      const ChatMessage(role: 'user', content: 'kerjakan'),
    ];
    _appendToolResult(messages, 'decide', 0, big);
    _appendToolResult(messages, 'decide', 1, big);
    _appendToolResult(messages, 'decide', 2, big);
    final ctx = AgentContext(
      messages: messages,
      tools: const [],
      session: Session(id: 's', channel: 'cli', userKey: 'u'),
    );
    final compactor = Compactor(
      maxToolResultChars: 100,
      keepLastToolResults: 2,
      keepLastPerTool: const {'decide': 0},
      excludeTools: const {'decide'},
    );
    final out = compactor.pruneToolResults(ctx);
    final toolMsgs = out.messages.where((m) => m.role == 'tool').toList();
    for (final m in toolMsgs) {
      expect(m.content, big);
    }
  });
}
