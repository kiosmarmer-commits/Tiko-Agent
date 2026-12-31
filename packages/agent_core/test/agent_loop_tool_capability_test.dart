import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:test/test.dart';

class _NonToolProvider implements LlmProvider {
  @override
  String get id => 'plain';
  @override
  Capabilities get capabilities => const Capabilities(toolCalling: false);
  ChatRequest? request;
  @override
  Stream<LlmEvent> chat(ChatRequest req) {
    request = req;
    return Stream<LlmEvent>.fromIterable([
      const LlmTextDelta('ok'),
      const LlmDone(),
    ]);
  }
}

void main() {
  test('provider non-tool tidak menerima tools atau toolChoice', () async {
    final provider = _NonToolProvider();
    final loop = AgentLoop(
      router: Router(providers: {'plain': provider}, defaultProviderId: 'plain'),
      contextBuilder: ContextBuilder(),
      compactor: Compactor(),
      gate: AllowAllGate(),
      executor: MockToolExecutor(),
      memory: NoopMemory(),
      reply: (message, text) async {},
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

    expect(provider.request, isNotNull);
    expect(provider.request!.tools, isEmpty);
    expect(provider.request!.toolChoice, isNull);
  });
}
