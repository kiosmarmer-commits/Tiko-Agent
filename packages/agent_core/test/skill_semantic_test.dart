import 'dart:math';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

Skill _skill(
  String slug, {
  SkillStatus status = SkillStatus.approved,
  bool disableModelInvocation = false,
}) {
  return Skill(
    slug: slug,
    name: slug,
    description: 'deskripsi $slug untuk pengujian',
    body: 'isi $slug',
    triggers: ['trigger-$slug'],
    status: status,
    disableModelInvocation: disableModelInvocation,
  );
}

/// Embedder deterministik offline: vektor karakter frekuensi 26-slot
/// (bobot huruf pertama kata diperkuat) — mirip hanya bila teks mirip.
Future<List<double>?> charFreqEmbed(String text) async {
  final v = List<double>.filled(26, 0);
  for (final ch in text.toLowerCase().codeUnits) {
    if (ch >= 0x61 && ch <= 0x7a) v[ch - 0x61] += 1;
  }
  final norm = sqrt(v.fold<double>(0, (a, b) => a + b * b));
  if (norm == 0) return null;
  return [for (final x in v) x / norm];
}

void main() {
  group('SkillSemanticMatcher (docs/104)', () {
    test('kosinus: query mirip deskriptor menang atas yang tidak mirip',
        () async {
      final matcher = SkillSemanticMatcher(embed: charFreqEmbed);
      final a = _skill('ringkas-waktu');
      final b = _skill('prediksi-pasar');
      final hit = await matcher.match(
        'ringkas-waktu ringkas-waktu ringkas-waktu',
        [a, b],
      );
      expect(hit, isNotEmpty);
      expect(hit.first.slug, 'ringkas-waktu');
    });

    test('di bawah ambang → tidak ada kandidat', () async {
      final matcher = SkillSemanticMatcher(
        embed: charFreqEmbed,
        threshold: 0.999,
      );
      final result = await matcher.match(
        'teks acak tak berkaitan xyz',
        [_skill('a'), _skill('b')],
      );
      expect(result, isEmpty);
    });

    test('embedder gagal → fail-open kosong (never-raises)', () async {
      final matcher = SkillSemanticMatcher(
        embed: (text) async => throw Exception('provider down'),
      );
      final result = await matcher.match('apa pun', [_skill('a')]);
      expect(result, isEmpty);
    });

    test('embedder null/vektor kosong → fail-open kosong', () async {
      final matcher =
          SkillSemanticMatcher(embed: (text) async => null);
      expect(await matcher.match('q', [_skill('a')]), isEmpty);
      expect(
        await SkillSemanticMatcher(embed: (text) async => const [])
            .match('q', [_skill('a')]),
        isEmpty,
      );
    });

    test('query kosong → kosong', () async {
      final matcher = SkillSemanticMatcher(embed: charFreqEmbed);
      expect(await matcher.match('   ', [_skill('a')]), isEmpty);
      expect(await matcher.match('q', const []), isEmpty);
    });

    test('tie-break deterministik: slug lexicographic', () async {
      final matcher = SkillSemanticMatcher(
        embed: (_) async => const [1.0, 0.0],
      );
      final result = await matcher.match('q', [_skill('zeta'), _skill('alfa')]);
      expect(result.map((s) => s.slug), ['alfa', 'zeta']);
    });

    test('threshold di-clamp 0.5..0.99', () {
      expect(
        SkillSemanticMatcher(embed: charFreqEmbed, threshold: 0.1)
            .clampedThreshold,
        0.5,
      );
      expect(
        SkillSemanticMatcher(embed: charFreqEmbed, threshold: 1.0)
            .clampedThreshold,
        0.99,
      );
      expect(
        SkillSemanticMatcher(embed: charFreqEmbed, threshold: 0.82)
            .clampedThreshold,
        0.82,
      );
    });

    test('cache: vektor deskriptor di-cache per slug dan bisa direset',
        () async {
      var calls = 0;
      Future<List<double>?> embed(String text) async {
        calls++;
        return const [1.0, 0.0];
      }

      final matcher = SkillSemanticMatcher(embed: embed);
      await matcher.score('q1', _skill('a'));
      await matcher.score('q2', _skill('a'));
      expect(calls, 3); // 1 query + 1 descriptor (cached saat score kedua)
      matcher.clearCache();
      await matcher.score('q3', _skill('a'));
      expect(calls, 5); // + 1 query + 1 descriptor lagi
    });
  });
}
