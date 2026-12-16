/// Matching semantik skill (docs/104): fallback deterministik untuk
/// [SkillRegistry.match] yang hanya substring — query diparafrase tanpa
/// trigger kata-kata persis tetap bisa menemukan skill yang tepat.
///
/// Prinsip additive (docs/67/68):
/// - Default off — host membangun matcher hanya bila knob
///   `agent.skill_semantic` aktif DAN embedder tersedia; tanpa embedder
///   [match] selalu kosong (fail-open).
/// - Never-raises: kegagalan embed per kandidat dilewati (fail-open).
/// - Vektor deskripsi skill di-cache per slug sekali (deskripsi skill
///   immutable selama registry hidup); cache direset via [clearCache]
///   saat host reload skill.
library;

import 'skills.dart';
import 'llm_response_cache.dart' show cosineSimilarity;

/// Fungsi embedding disuntik host (provider `memory.embed` atau fallback
/// hashing offline); return null/empty berarti gagal → kandidat dilewati.
typedef SkillEmbedder = Future<List<double>?> Function(String text);

/// Matcher semantik skill: query vs deskriptor skill (`name` + deskripsi +
/// triggers) via kosinus. Mengembalikan kandidat terurut skor desc,
/// tie-break slug — deterministik.
class SkillSemanticMatcher {
  SkillSemanticMatcher({
    required Future<List<double>?> Function(String text) embed,
    this.threshold = 0.82,
  })  : _embed = embed,
        assert(threshold > 0 && threshold <= 1);

  final SkillEmbedder _embed;

  /// Ambang kosinus 0..1; di-clamp 0.5..0.99 (di bawah 0.5 matching jadi
  /// terlalu longgar, di atas 0.99 mustahil tercapai).
  final double threshold;

  double get clampedThreshold {
    final t = threshold;
    if (t < 0.5) return 0.5;
    if (t > 0.99) return 0.99;
    return t;
  }

  final Map<String, List<double>> _descriptorVectors = {};

  /// Reset cache vektor deskriptor — dipanggil host setelah reload skill.
  void clearCache() => _descriptorVectors.clear();

  String _descriptor(Skill s) => [
        s.name,
        s.description,
        ...s.triggers,
      ].join(' \u2014 ');

  Future<List<double>?> _vectorFor(Skill s) async {
    final cached = _descriptorVectors[s.slug];
    if (cached != null) return cached;
    List<double>? v;
    try {
      v = await _embed(_descriptor(s));
    } catch (_) {
      return null;
    }
    if (v == null || v.isEmpty) return null;
    _descriptorVectors[s.slug] = v;
    return v;
  }

  /// Skor kosinus query terhadap satu skill (null bila embed gagal).
  Future<double?> score(String query, Skill skill) async {
    if (query.trim().isEmpty) return null;
    List<double>? queryVector;
    try {
      queryVector = await _embed(query);
    } catch (_) {
      return null;
    }
    if (queryVector == null || queryVector.isEmpty) return null;
    final skillVector = await _vectorFor(skill);
    if (skillVector == null || skillVector.isEmpty) return null;
    return cosineSimilarity(queryVector, skillVector);
  }

  /// Kandidat skill yang deskriptornya mirip [query] (skor >= ambang),
  /// urut skor desc, tie-break slug. Tidak pernah melempar — kegagalan
  /// embedder menghasilkan daftar kosong (fail-open).
  Future<List<Skill>> match(String query, List<Skill> candidates) async {
    if (query.trim().isEmpty || candidates.isEmpty) return const [];
    final scored = <(Skill, double)>[];
    for (final s in candidates) {
      final v = await score(query, s);
      if (v != null && v >= clampedThreshold) {
        scored.add((s, v));
      }
    }
    scored.sort((a, b) {
      final byScore = b.$2.compareTo(a.$2);
      if (byScore != 0) return byScore;
      return a.$1.slug.compareTo(b.$1.slug);
    });
    return [for (final pair in scored) pair.$1];
  }
}
