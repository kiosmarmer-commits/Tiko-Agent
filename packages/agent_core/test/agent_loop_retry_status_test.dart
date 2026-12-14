// docs/67 (parity Portkey `retry.on_status_codes`) — kode status HTTP
// tambahan dari config di-retry di provider sama (jalur backoff rate limit)
// sebelum fallback. Default kosong = perilaku lama (langsung fallback).
import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart' show AllowAllGate, MockToolExecutor, NoopMemory;
import 'package:test/test.dart';

/// Provider yang gagal N kali pertama dengan kode status tertentu, lalu
/// berhasil. Deterministik, tanpa waktu nyata selain backoff 800ms.
class _FlakyProvider extends LlmProvider {
  _FlakyProvider(this.failTimes, this.statusCode);
  final int failTimes;
  final int statusCode;
  int _calls = 0;

  @override
  String get id => 'flaky';

  @override
  Capabilities get capabilities =>
      const Capabilities(toolCalling: false, streaming: false);

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    _calls++;
    if (_calls <= failTimes) {
      yield LlmError('overloaded', code: '$statusCode');
      return;
    }
    yield const LlmTextDelta('sudah pulih');
    yield const LlmDone();
  }
}

class _SecondProvider extends LlmProvider {
  @override
  String get id => 'kedua';

  @override
  Capabilities get capabilities =>
      const Capabilities(toolCalling: false, streaming: false);

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    yield const LlmTextDelta('dari fallback');
    yield const LlmDone();
  }
}

Session _session() => Session(id: 's', channel: 'cli', userKey: 'u');

AgentLoop _loop(Router router, {List<int> retryStatusCodes = const []}) =>
    AgentLoop(
      router: router,
      contextBuilder: ContextBuilder(),
      compactor: Compactor(),
      gate: AllowAllGate(),
      executor: MockToolExecutor(),
      memory: NoopMemory(),
      reply: (m, text) async {},
      config: AgentConfig(maxIterations: 4, retryStatusCodes: retryStatusCodes),
    );

void main() {
  test('tanpa knob: 503 langsung fallback ke provider berikutnya', () async {
    final replies = <String>[];
    final loop = AgentLoop(
      router: Router(
        providers: {
          'flaky': _FlakyProvider(1, 503),
          'kedua': _SecondProvider(),
        },
        defaultProviderId: 'flaky',
      ),
      contextBuilder: ContextBuilder(),
      compactor: Compactor(),
      gate: AllowAllGate(),
      executor: MockToolExecutor(),
      memory: NoopMemory(),
      reply: (m, text) async => replies.add(text),
      config: const AgentConfig(maxIterations: 4),
    );
    await loop.handle(
      InboundMessage(
          channel: 'cli', userKey: 'u', sessionKey: 'cli:u', text: 'halo'),
      _session(),
    );
    expect(replies.join(' '), contains('dari fallback'));
  });

  test('knob retry_status_codes [503]: retry provider sama lalu sukses',
      () async {
    final flaky = _FlakyProvider(1, 503);
    final loop = _loop(
      Router(
        providers: {
          'flaky': flaky,
          'kedua': _SecondProvider(),
        },
        defaultProviderId: 'flaky',
      ),
      retryStatusCodes: const [503],
    );
    // Reply callback dari _loop membuang teks; tangkap ulang via provider.
    await loop.handle(
      InboundMessage(
          channel: 'cli', userKey: 'u', sessionKey: 'cli:u', text: 'halo'),
      _session(),
    );
    expect(flaky._calls, 2);
  });

  test('knob aktif tapi provider gagal terus: tetap fallback', () async {
    final replies = <String>[];
    final flaky = _FlakyProvider(99, 503);
    final loop = AgentLoop(
      router: Router(
        providers: {
          'flaky': flaky,
          'kedua': _SecondProvider(),
        },
        defaultProviderId: 'flaky',
      ),
      contextBuilder: ContextBuilder(),
      compactor: Compactor(),
      gate: AllowAllGate(),
      executor: MockToolExecutor(),
      memory: NoopMemory(),
      reply: (m, text) async => replies.add(text),
      config: const AgentConfig(maxIterations: 4, retryStatusCodes: [503]),
    );
    await loop.handle(
      InboundMessage(
          channel: 'cli', userKey: 'u', sessionKey: 'cli:u', text: 'halo'),
      _session(),
    );
    expect(flaky._calls, 2);
    expect(replies.join(' '), contains('dari fallback'));
  });
}
