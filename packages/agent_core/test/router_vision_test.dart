import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

class _FixedProvider extends LlmProvider {
  _FixedProvider(this.pid, {this.hasVision = false});
  final String pid;
  final bool hasVision;
  @override
  String get id => pid;
  @override
  Capabilities get capabilities =>
      Capabilities(toolCalling: false, streaming: false, vision: hasVision);
  @override
  Stream<LlmEvent> chat(ChatRequest req) => const Stream.empty();
}

Session _session(String id) =>
    Session(id: id, channel: 'cli', userKey: 'local');

void main() {
  test('needsVision: turn gambar diroute ke provider ber-capability vision',
      () async {
    final router = Router(
      providers: {
        'text-only': _FixedProvider('text-only'),
        'vision-pro': _FixedProvider('vision-pro', hasVision: true),
      },
      defaultProviderId: 'text-only',
    );
    final d = await router.route(
      'jelaskan gambar ini',
      _session('s1'),
      needsVision: true,
    );
    expect(d.providerId, 'vision-pro');
  });

  test('needsVision tanpa provider vision: fail-open ke provider normal',
      () async {
    final router = Router(
      providers: {'alpha': _FixedProvider('alpha')},
      defaultProviderId: 'alpha',
    );
    final d = await router.route(
      'halo',
      _session('s1'),
      needsVision: true,
    );
    expect(d.providerId, 'alpha');
  });

  test('tanpa needsVision: provider text-only biasa terpilih', () async {
    final router = Router(
      providers: {
        'text-only': _FixedProvider('text-only'),
        'vision-pro': _FixedProvider('vision-pro', hasVision: true),
      },
      defaultProviderId: 'text-only',
    );
    final d = await router.route('halo', _session('s1'));
    expect(d.providerId, 'text-only');
  });
}
