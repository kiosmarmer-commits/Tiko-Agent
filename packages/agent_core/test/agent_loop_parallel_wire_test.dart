import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:test/test.dart';

class _ParallelProvider extends LlmProvider {
  @override
  String get id => 'parallel';
  @override
  Capabilities get capabilities => const Capabilities(toolCalling: true);
  final requests = <ChatRequest>[];

  @override
  Stream<LlmEvent> chat(ChatRequest request) {
    requests.add(request);
    if (requests.length == 1) {
      return Stream<LlmEvent>.fromIterable([
        const LlmToolCall(
          ToolCall(id: 'a', name: 'calc', args: {'expression': '1+1'}),
        ),
        const LlmToolCall(ToolCall(id: 'b', name: 'datetime', args: {})),
        const LlmDone(finishReason: 'tool_calls'),
      ]);
    }
    return Stream<LlmEvent>.fromIterable([
      const LlmTextDelta('selesai'),
      const LlmDone(),
    ]);
  }
}

class _Executor implements ToolExecutor {
  @override
  Future<ToolResult> run(ToolCall call, ToolContext context) async =>
      ToolResult(callId: call.id, content: 'ok-${call.name}');
}

class _LoopBatchProvider extends LlmProvider {
  @override
  String get id => 'loop-batch';
  @override
  Capabilities get capabilities => const Capabilities(toolCalling: true);
  final requests = <ChatRequest>[];

  ToolCall _call(String id) => ToolCall(
        id: id,
        name: 'calc',
        args: const {'expression': '1+1'},
      );

  @override
  Stream<LlmEvent> chat(ChatRequest request) {
    requests.add(request);
    if (requests.length == 1) {
      return Stream<LlmEvent>.fromIterable([
        LlmToolCall(_call('first')),
        const LlmDone(finishReason: 'tool_calls'),
      ]);
    }
    if (requests.length == 2) {
      return Stream<LlmEvent>.fromIterable([
        LlmToolCall(_call('a')),
        LlmToolCall(_call('b')),
        LlmToolCall(_call('c')),
        const LlmDone(finishReason: 'tool_calls'),
      ]);
    }
    return Stream<LlmEvent>.fromIterable([
      const LlmTextDelta('selesai'),
      const LlmDone(),
    ]);
  }
}

void main() {
  test('AgentLoop mengirim satu batch parallel tool call yang utuh', () async {
    final provider = _ParallelProvider();
    final loop = AgentLoop(
      router: Router(
        providers: {'parallel': provider},
        defaultProviderId: 'parallel',
      ),
      contextBuilder: ContextBuilder(),
      compactor: Compactor(),
      gate: AllowAllGate(),
      executor: _Executor(),
      memory: NoopMemory(),
      reply: (message, text) async {},
    );

    await loop.handle(
      const InboundMessage(
        channel: 'cli',
        userKey: 'u',
        sessionKey: 'cli:u',
        text: 'hitung 1+1 dan cek waktu',
      ),
      Session(id: 's', channel: 'cli', userKey: 'u'),
    );

    expect(provider.requests, hasLength(2));
    final messages = provider.requests[1].messages;
    final assistantCalls = messages
        .where((message) => message.role == 'assistant' &&
            message.toolCalls != null &&
            message.toolCalls!.isNotEmpty)
        .toList();
    expect(assistantCalls, hasLength(1));
    expect(
      assistantCalls.single.toolCalls!.map((call) => call.id),
      ['a', 'b'],
    );
    expect(
      messages
          .where((message) => message.role == 'tool')
          .map((message) => message.toolCallId),
      ['a', 'b'],
    );
  });

  test('reprompt loop mempertahankan seluruh hasil batch', () async {
    final provider = _LoopBatchProvider();
    final loop = AgentLoop(
      router: Router(
        providers: {'loop-batch': provider},
        defaultProviderId: 'loop-batch',
      ),
      contextBuilder: ContextBuilder(),
      compactor: Compactor(enabled: false),
      gate: AllowAllGate(),
      executor: _Executor(),
      memory: NoopMemory(),
      reply: (message, text) async {},
      config: const AgentConfig(maxIterations: 5, maxToolCalls: 20),
    );

    await loop.handle(
      const InboundMessage(
        channel: 'cli',
        userKey: 'u',
        sessionKey: 'cli:u',
        text: 'hitung 1+1',
      ),
      Session(id: 's', channel: 'cli', userKey: 'u'),
    );

    expect(provider.requests, hasLength(3));
    expect(
      provider.requests[2].messages
          .where((message) => message.role == 'tool')
          .map((message) => message.toolCallId),
      ['first', 'a', 'b', 'c'],
    );
  });
}
