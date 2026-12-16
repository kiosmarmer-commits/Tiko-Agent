/// Semantic router ala **semantic-router** (aurelio-labs/semantic-router,
/// docs/102): query diarahkan ke target (mis. provider id) berdasarkan
/// kemiripan kosinus terhadap contoh utterance per route — bukan keyword.
///
/// Prinsip additive (docs/67/68):
/// - Default off — host membangun router hanya bila knob `routing.semantic`
///   aktif DAN embedder tersedia; tanpa embedder classify selalu null
///   (fail-open, alasan jujur `no_embedder`).
/// - Never-raises: kegagalan embed/decide → null (perilaku lama).
/// - Observability bebas-konten: match hanya membawa nama route + skor.
library;

import 'llm_response_cache.dart' show cosineSimilarity;

/// Satu route semantik: nama + provider tujuan + contoh utterance.
class SemanticRoute {
  const SemanticRoute({
    required this.name,
    required this.providerId,
    required this.examples,
  });

  /// Nama route (observability, bebas-konten).
  final String name;

  /// Provider id tujuan; host memvalidasi keberadaannya (fail-open bila
  /// tidak dikenal).
  final String providerId;

  /// Contoh utterance (min. 1) yang mewakili intent route ini.
  final List<String> examples;

  bool get isValid =>
      name.trim().isNotEmpty &&
      providerId.trim().isNotEmpty &&
      examples.any((e) => e.trim().isNotEmpty);
}

/// Hasil classify: route terbaik + skor kosinus.
class SemanticRouteMatch {
  const SemanticRouteMatch({required this.route, required this.score});

  final SemanticRoute route;
  final double score;
}

/// Router semantik: classify query → route dengan skor kosinus maksimum
/// terhadap contoh utterance (embedding contoh di-cache sekali per teks).
class SemanticRouter {
  SemanticRouter({
    required this.routes,
    required Future<List<double>?> Function(String text) embed,
    this.threshold = 0.82,
  })  : _embed = embed,
        assert(routes.isNotEmpty);

  final List<SemanticRoute> routes;
  final Future<List<double>?> Function(String text) _embed;

  /// Ambang kosinus 0..1; di-clamp 0.5..0.99 (di bawah 0.5 routing jadi
  /// terlalu longgar, di atas 0.99 mustahil tercapai).
  final double threshold;

  final Map<String, List<double>> _exampleVectors = {};

  double get clampedThreshold {
    final t = threshold;
    if (t < 0.5) return 0.5;
    if (t > 0.99) return 0.99;
    return t;
  }

  /// Klasifikasi [query]. Mengembalikan null bila: tidak ada route valid,
  /// embedder gagal/kosong (`no_embedder`), atau skor terbaik di bawah
  /// ambang (`below_threshold`). Never-raises — kegagalan apa pun
  /// diperlakukan miss fail-open.
  Future<SemanticRouteMatch?> classify(String query) async {
    final valid = routes.where((r) => r.isValid).toList();
    if (valid.isEmpty || query.trim().isEmpty) return null;
    List<double>? queryVector;
    try {
      queryVector = await _embed(query);
    } catch (_) {
      return null;
    }
    if (queryVector == null || queryVector.isEmpty) return null;

    String? bestRouteKey;
    var bestScore = 0.0;
    for (final route in valid) {
      for (final example in route.examples) {
        final trimmed = example.trim();
        if (trimmed.isEmpty) continue;
        final vector = await _exampleVector(trimmed);
        if (vector == null || vector.isEmpty) continue;
        final score = cosineSimilarity(queryVector, vector);
        if (score > bestScore) {
          bestScore = score;
          bestRouteKey = trimmed;
        }
      }
    }
    if (bestRouteKey == null || bestScore < clampedThreshold) return null;
    for (final route in valid) {
      if (route.examples.any((e) => e.trim() == bestRouteKey)) {
        return SemanticRouteMatch(route: route, score: bestScore);
      }
    }
    return null;
  }

  /// Embed contoh sekali dan cache (contoh statis antar-turn). Gagal embed
  /// → null (contoh dilewati, tidak menggagalkan classify).
  Future<List<double>?> _exampleVector(String example) async {
    final cached = _exampleVectors[example];
    if (cached != null) return cached;
    List<double>? vector;
    try {
      vector = await _embed(example);
    } catch (_) {
      return null;
    }
    if (vector == null || vector.isEmpty) return null;
    _exampleVectors[example] = vector;
    return vector;
  }
}
