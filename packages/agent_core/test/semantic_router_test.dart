import 'dart:async';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

/// Embedder palsu deterministik: vektor 2D dari kata kunci utama — cukup
/// untuk menguji mekanika kosinus tanpa model nyata.
Future<List<double>> fakeEmbed(String text) async {
  final t = text.toLowerCase();
  return [
    t.contains('kode') || t.contains('code') ? 1.0 : 0.0,
    t.contains('resepsi') || t.contains('recipe') ? 1.0 : 0.0,
  ];
}

void main() {
  group('SemanticRouter — routing semantik (docs/102)', () {
    test('route cocok di atas ambang mengembalikan match', () async {
      final router = SemanticRouter(
        routes: [
          const SemanticRoute(
            name: 'coding',
            providerId: 'prov-code',
            examples: ['tolong tulis kode', 'perbaiki code ini'],
          ),
          const SemanticRoute(
            name: 'memasak',
            providerId: 'prov-kitchen',
            examples: ['resep masakan rendang'],
          ),
        ],
        embed: fakeEmbed,
        threshold: 0.8,
      );
      final match = await router.classify('tolong tulis kode unit test');
      expect(match, isNotNull);
      expect(match!.route.providerId, 'prov-code');
      expect(match.score, greaterThanOrEqualTo(0.8));
    });

    test('di bawah ambang → null (fail-open, bukan route asal)', () async {
      final router = SemanticRouter(
        routes: [
          const SemanticRoute(
            name: 'coding',
            providerId: 'prov-code',
            examples: ['tulis kode'],
          ),
        ],
        embed: fakeEmbed,
        threshold: 0.9,
      );
      expect(await router.classify('resep masakan rendang'), isNull);
    });

    test('embedder gagal → null (never-raises, alasan jujur)', () async {
      final router = SemanticRouter(
        routes: [
          const SemanticRoute(
            name: 'coding',
            providerId: 'prov-code',
            examples: ['tulis kode'],
          ),
        ],
        embed: (String _) async => throw StateError('embedder down'),
        threshold: 0.8,
      );
      expect(await router.classify('tulis kode'), isNull);
    });

    test('embedder kosong → null', () async {
      final router = SemanticRouter(
        routes: [
          const SemanticRoute(
            name: 'coding',
            providerId: 'prov-code',
            examples: ['tulis kode'],
          ),
        ],
        embed: (String _) async => const [],
        threshold: 0.8,
      );
      expect(await router.classify('tulis kode'), isNull);
    });

    test('route invalid dilewati; tanpa route valid → null', () async {
      final router = SemanticRouter(
        routes: [
          const SemanticRoute(
              name: '', providerId: 'p', examples: ['x']),
        ],
        embed: fakeEmbed,
        threshold: 0.5,
      );
      expect(await router.classify('apa saja'), isNull);
    });

    test('ambang di-clamp ke 0.5..0.99', () {
      final low = SemanticRouter(
        routes: [
          const SemanticRoute(
              name: 'r', providerId: 'p', examples: ['x'])
        ],
        embed: fakeEmbed,
        threshold: 0.01,
      );
      final high = SemanticRouter(
        routes: [
          const SemanticRoute(
              name: 'r', providerId: 'p', examples: ['x'])
        ],
        embed: fakeEmbed,
        threshold: 1.5,
      );
      expect(low.threshold, 0.01);
      expect(low.clampedThreshold, 0.5);
      expect(high.clampedThreshold, 0.99);
    });

    test('embedding contoh di-cache (embedder dipanggil sekali per contoh)',
        () async {
      var calls = 0;
      Future<List<double>> countingEmbed(String text) async {
        calls++;
        return fakeEmbed(text);
      }

      final router = SemanticRouter(
        routes: [
          const SemanticRoute(
            name: 'coding',
            providerId: 'prov-code',
            examples: ['tulis kode'],
          ),
        ],
        embed: countingEmbed,
        threshold: 0.5,
      );
      await router.classify('tulis kode');
      final afterFirst = calls;
      await router.classify('tulis kode');
      expect(calls, afterFirst + 1);
    });
  });
}
