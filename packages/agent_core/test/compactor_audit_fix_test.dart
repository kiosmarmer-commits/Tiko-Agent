import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

class _CapturingProvider implements LlmProvider {
  _CapturingProvider(this.text);

  final String text;
  final requests = <ChatRequest>[];

  @override
  String get id => 'capturing-summary';

  @override
  Capabilities get capabilities => const Capabilities();

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    requests.add(req);
    yield LlmTextDelta(text);
    yield const LlmDone();
  }

  @override
  Future<List<double>> embed(String text) async => const [];
}

ChatMessage _noise(int i, [int chars = 200]) => ChatMessage(
      role: i.isEven ? 'user' : 'assistant',
      content: 'pesan-$i ${'x' * chars}',
    );

AgentContext _ctx(List<ChatMessage> messages) => AgentContext(
      messages: messages,
      tools: const [],
      session: Session(id: 's', channel: 'cli', userKey: 'u'),
    );

void main() {
  test('force /compact pada history pendek tidak menduplikasi konten',
      () async {
    final compactor = Compactor(keepLastN: 6);
    final ctx = _ctx([_noise(1), _noise(2), _noise(3)]);
    final out = await compactor.maybeCompact(ctx, force: true);
    expect(out.messages.length, 3, reason: 'tidak ada pesan dibuang \u2014 '
        'memaksa ringkasan hanya menduplikasi konten verbatim');
    expect(
      out.messages.any((m) => m.content.contains('Ringkasan percakapan')),
      isFalse,
      reason: 'tanpa pesan dibuang tidak boleh ada ringkasan ditambahkan',
    );
  });

  test('transkrip LLM memuat konten penuh (bukan cap 120 char / 12 pesan)',
      () async {
    const marker = 'PATH-UNIK-decision-file:///workspace/src/app.dart';
    final provider = _CapturingProvider('ringkasan');
    final compactor = Compactor(keepLastN: 2, llm: provider);
    final messages = <ChatMessage>[
      for (var i = 1; i <= 30; i++) _noise(i, 300),
      const ChatMessage(
        role: 'user',
        content: 'keputusan penting: PATH-UNIK-decision-'
            'file:///workspace/src/app.dart',
      ),
      _noise(99),
      _noise(100),
    ];
    await compactor.maybeCompact(_ctx(messages), force: true);
    expect(provider.requests, hasLength(1));
    final transcript = provider.requests.single.messages.last.content;
    expect(transcript.contains(marker), isTrue,
        reason: 'pesan terbaru yang dibuang harus utuh di transkrip \u2014 '
            'batas lama take(12) dari awal membuangnya');
    expect(transcript.length, greaterThan(120 * 12),
        reason: 'transkrip LLM tidak boleh dibatasi 120 char/pesan');
  });

  test('batas potong tidak menyisakan tool result yatim', () async {
    final compactor = Compactor(keepLastN: 2);
    final messages = <ChatMessage>[
      for (var i = 1; i <= 10; i++) _noise(i),
      const ChatMessage(
        role: 'assistant',
        content: '',
        toolCalls: [
          ToolCall(id: 'call-1', name: 'read_file', args: {}),
        ],
      ),
      const ChatMessage(
        role: 'tool',
        name: 'read_file',
        toolCallId: 'call-1',
        content: 'hasil tool',
      ),
    ];
    final out = await compactor.maybeCompact(_ctx(messages), force: true);
    final firstKept = out.messages
        .where((m) => !m.content.startsWith('Ringkasan percakapan'))
        .first;
    expect(firstKept.role, isNot('tool'),
        reason: 'tool result tanpa assistant pemanggilnya akan ditolak '
            'API OpenAI/Anthropic (400)');
  });

  test('output tool yang berisi penanda aturan tidak dianggap pesan aturan',
      () async {
    final compactor = Compactor(keepLastN: 2);
    const toolContent = 'jangan pernah lupa backup sebelum deploy';
    final messages = <ChatMessage>[
      for (var i = 1; i <= 8; i++) _noise(i),
      _noise(99),
      const ChatMessage(
        role: 'tool',
        name: 'policy_reader',
        content: toolContent,
      ),
      _noise(100),
    ];
    final out = await compactor.maybeCompact(_ctx(messages), force: true);
    final nonSummary = out.messages
        .where((m) => !m.content.startsWith('Ringkasan percakapan'))
        .toList();
    final toolCount =
        nonSummary.where((m) => m.content == toolContent).length;
    expect(toolCount, 1,
        reason: 'pesan tool tidak boleh dicabut dari urutan dan '
            'diduplikasi sebagai aturan di depan');
    final toolIdx = nonSummary.indexWhere((m) => m.content == toolContent);
    expect(toolIdx, greaterThan(0),
        reason: 'tool result tetap pada posisi kronologisnya, '
            'tidak dipindah ke depan');
    expect(nonSummary.first.role, isNot('tool'),
        reason: 'adjacency protokol tool_call/tool_result tetap utuh');
  });
}
