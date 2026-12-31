import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

class _Provider implements LlmProvider {
  _Provider(this.id, this.toolCalling);
  @override
  final String id;
  final bool toolCalling;
  @override
  Capabilities get capabilities => Capabilities(toolCalling: toolCalling);
  @override
  Stream<LlmEvent> chat(ChatRequest request) => const Stream.empty();
}

Session _session() => Session(id: 's', channel: 'test', userKey: 'u');

void main() {
  test('turn ber-tool memprioritaskan provider capable meski default non-tool', () async {
    final router = Router(
      providers: {
        'plain': _Provider('plain', false),
        'capable': _Provider('capable', true),
      },
      defaultProviderId: 'plain',
    );

    final decision = await router.route('hitung 1+1', _session());

    expect(decision.needTools, isTrue);
    expect(decision.providerId, 'capable');
  });

  test('fallback ber-tool melewati provider non-tool pada pass pertama', () {
    final plain = _Provider('plain', false);
    final capable = _Provider('capable', true);
    final failed = _Provider('failed', false);
    final router = Router(
      providers: {'failed': failed, 'plain': plain, 'capable': capable},
    );
    final decision = RouteDecision(
      llm: failed,
      providerId: 'failed',
      needTools: true,
      fallbackIds: ['plain', 'capable'],
    );

    expect(router.nextFallback(decision, 'failed')?.id, 'capable');
  });

  test('tanpa provider capable routing tetap fail-open', () async {
    final router = Router(
      providers: {'plain': _Provider('plain', false)},
      defaultProviderId: 'plain',
    );

    final decision = await router.route('hitung 1+1', _session());

    expect(decision.providerId, 'plain');
  });
}
