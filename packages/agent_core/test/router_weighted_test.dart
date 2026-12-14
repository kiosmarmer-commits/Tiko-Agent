// docs/67 (parity Portkey `strategy.mode: loadbalance`) — load-balancing
// berbobot di Router: weighted-random di antara provider sehat saat knob
// aktif dan tidak ada pin eksplisit; deterministik lewat Random tersuntik.
import 'dart:math';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

class _FixedProvider extends LlmProvider {
  _FixedProvider(this.pid, {this.callsTools = false});
  final String pid;
  final bool callsTools;
  @override
  String get id => pid;

  @override
  Capabilities get capabilities =>
      Capabilities(toolCalling: callsTools, streaming: false);

  @override
  Stream<LlmEvent> chat(ChatRequest req) => const Stream.empty();
}

Session _session(String id) =>
    Session(id: id, channel: 'cli', userKey: 'local');

void main() {
  group('Router weighted selection (docs/67)', () {
    test('knob off: perilaku lama (skor tertinggi deterministik)', () async {
      final router = Router(
        providers: {
          'alpha': _FixedProvider('alpha'),
          'beta': _FixedProvider('beta'),
        },
        providerWeights: const {'alpha': 1, 'beta': 9},
        weightedSelection: false,
        random: Random(1),
      );
      for (var i = 0; i < 10; i++) {
        final d = await router.route('halo', _session('s$i'));
        router.releaseProbe(d.providerId);
        expect(d.providerId, 'alpha');
      }
      expect(router.weightedPickSnapshot(), isEmpty);
    });

    test('knob on: distribusi mengikuti bobot (1 vs 9)', () async {
      final router = Router(
        providers: {
          'alpha': _FixedProvider('alpha'),
          'beta': _FixedProvider('beta'),
        },
        providerWeights: const {'alpha': 1, 'beta': 9},
        weightedSelection: true,
        random: Random(42),
      );
      final counts = <String, int>{};
      for (var i = 0; i < 200; i++) {
        final d = await router.route('halo', _session('s$i'));
        router.releaseProbe(d.providerId);
        counts[d.providerId] = (counts[d.providerId] ?? 0) + 1;
      }
      // Bukan determinisme skor: kedua provider terpilih, beta dominan.
      expect(counts.keys.toSet().contains('beta'), isTrue);
      expect(counts['beta']!, greaterThan(counts['alpha']! * 3));
      expect(
        counts['beta']! + (counts['alpha'] ?? 0),
        200,
      );
      expect(router.weightedPickSnapshot()['beta']!, greaterThan(0));
    });

    test('pin eksplisit menang atas weighted selection', () async {
      final router = Router(
        providers: {
          'alpha': _FixedProvider('alpha'),
          'beta': _FixedProvider('beta'),
        },
        providerWeights: const {'alpha': 1, 'beta': 9},
        weightedSelection: true,
        random: Random(42),
      );
      final d = await router.route(
        'halo',
        _session('s1'),
        preferredProviderId: 'alpha',
      );
      expect(d.providerId, 'alpha');
      expect(router.weightedPickSnapshot(), isEmpty);
    });

    test('default provider tanpa pin: ikut weighted pool', () async {
      final router = Router(
        providers: {
          'alpha': _FixedProvider('alpha'),
          'beta': _FixedProvider('beta'),
        },
        defaultProviderId: 'alpha',
        providerWeights: const {'alpha': 1, 'beta': 9},
        weightedSelection: true,
        random: Random(7),
      );
      final counts = <String, int>{};
      for (var i = 0; i < 100; i++) {
        final d = await router.route('halo', _session('s$i'));
        router.releaseProbe(d.providerId);
        counts[d.providerId] = (counts[d.providerId] ?? 0) + 1;
      }
      expect(counts['beta'] ?? 0, greaterThan(0));
    });

    test('bobot default 1 untuk provider tanpa entri (tetap terpilih)',
        () async {
      final router = Router(
        providers: {
          'alpha': _FixedProvider('alpha'),
          'beta': _FixedProvider('beta'),
        },
        providerWeights: const {'alpha': 1000},
        weightedSelection: true,
        random: Random(3),
      );
      var sawBeta = false;
      for (var i = 0; i < 100; i++) {
        final d = await router.route('halo', _session('s$i'));
        router.releaseProbe(d.providerId);
        if (d.providerId == 'beta') sawBeta = true;
      }
      expect(sawBeta, isTrue);
    });
  });
}
