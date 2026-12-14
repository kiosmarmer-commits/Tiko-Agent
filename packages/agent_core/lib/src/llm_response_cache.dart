/// Semantic cache jawaban LLM (docs/68, parity Portkey `cache.mode:
/// semantic`): jawaban untuk prompt yang cukup mirip (cosine ≥ threshold)
/// disajikan ulang tanpa memanggil provider.
///
/// Prinsip additive (pola docs/64–67):
/// - Default off — host membangun cache hanya bila knob config aktif DAN
///   embedder tersedia (`memory.embed`); tanpa embedder cache dorman
///   (lookup selalu miss dengan alasan `no_embedder` — jujur, fail-open).
/// - Never-raises: embedding gagal → miss; vektor kosong → skip store.
/// - Bebas-konten di observability: stats hanya angka, tanpa isi prompt.
///
/// Perbatasan yang jujur (docs/68 §3): cache ini TIDAK menyentuh agent loop
/// (jawaban ber-tool tidak boleh di-cache); wiring host saat ini terbatas
/// pada jalur Q&A sederhana (`tiko cascade`).
library;

import 'dart:math' as math;

/// Satu entri cache: vektor prompt + jawaban + waktu simpan.
class _CacheEntry {
  _CacheEntry({
    required this.vector,
    required this.answer,
    required this.storedAt,
  });

  final List<double> vector;
  final String answer;
  final DateTime storedAt;
}

/// Konfigurasi cache jawaban. Semua nilai di-clamp fail-open oleh host.
class LlmResponseCacheConfig {
  const LlmResponseCacheConfig({
    this.enabled = false,
    this.thresholdCosine = 0.95,
    this.ttlMinutes = 60,
    this.maxEntries = 128,
    this.minPromptChars = 8,
  });

  final bool enabled;

  /// Ambang cosine 0..1; prompt dengan kemiripan >= nilai ini dianggap sama.
  final double thresholdCosine;

  /// Umur maksimum entri dalam menit; <= 0 = tanpa kedaluwarsa.
  final int ttlMinutes;

  /// Batas jumlah entri; terlama dievict (FIFO sederhana).
  final int maxEntries;

  /// Prompt lebih pendek dari ini tidak di-cache (terlalu generik).
  final int minPromptChars;
}

/// Hasil lookup: hit dengan jawaban, atau miss dengan alasan bebas-konten.
class LlmCacheLookup {
  const LlmCacheLookup({this.answer, this.reason});

  final String? answer;

  /// hit | miss_below_threshold | miss_empty | no_embedder | too_short |
  /// expired (observability; tanpa isi prompt/jawaban).
  final String? reason;

  bool get isHit => answer != null;
}

/// Cosine similarity dengan guard norm-nol (hasil 0.0). Never-raises.
double cosineSimilarity(List<double> a, List<double> b) {
  if (a.isEmpty || b.isEmpty || a.length != b.length) return 0.0;
  var dot = 0.0;
  var normA = 0.0;
  var normB = 0.0;
  for (var i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    normA += a[i] * a[i];
    normB += b[i] * b[i];
  }
  if (normA <= 0 || normB <= 0) return 0.0;
  return dot / (math.sqrt(normA) * math.sqrt(normB));
}

/// Cache jawaban semantik in-memory (docs/68). Lookup meng-embed prompt,
/// mencari entri ter-mirip (cosine maksimum) yang belum kedaluwarsa, dan
/// mengembalikan jawabannya bila similarity >= threshold.
class LlmResponseCache {
  LlmResponseCache({
    required Future<List<double>?> Function(String text) embed,
    this.config = const LlmResponseCacheConfig(),
    DateTime Function()? clock,
  })  : _embed = embed,
        _clock = clock ?? (() => DateTime.now().toUtc());

  final Future<List<double>?> Function(String text) _embed;
  final LlmResponseCacheConfig config;
  final DateTime Function() _clock;

  final List<_CacheEntry> _entries = [];
  int _hits = 0;
  int _misses = 0;
  int _stores = 0;
  int _evictions = 0;

  /// Cari jawaban cache untuk [prompt]. Never-raises: kegagalan embedding
  /// dihitung miss `no_embedder`.
  Future<LlmCacheLookup> lookup(String prompt) async {
    if (!config.enabled) {
      return const LlmCacheLookup(reason: 'disabled');
    }
    if (prompt.trim().length < config.minPromptChars) {
      return const LlmCacheLookup(reason: 'too_short');
    }
    List<double>? query;
    try {
      query = await _embed(prompt);
    } catch (_) {
      query = null;
    }
    if (query == null || query.isEmpty) {
      return const LlmCacheLookup(reason: 'no_embedder');
    }
    final now = _clock();
    _evictExpired(now);
    String? bestAnswer;
    var bestSim = 0.0;
    for (final entry in _entries) {
      final sim = cosineSimilarity(query, entry.vector);
      if (sim > bestSim) {
        bestSim = sim;
        bestAnswer = entry.answer;
      }
    }
    if (bestAnswer != null && bestSim >= _threshold()) {
      _hits++;
      return LlmCacheLookup(answer: bestAnswer, reason: 'hit');
    }
    _misses++;
    return LlmCacheLookup(
      reason: bestAnswer == null ? 'miss_empty' : 'miss_below_threshold',
    );
  }

  /// Simpan jawaban untuk [prompt]. Gagal embedding / jawaban kosong /
  /// prompt terlalu pendek → skip diam-diam (fail-open).
  Future<void> store(String prompt, String answer) async {
    if (!config.enabled) return;
    if (answer.trim().isEmpty) return;
    if (prompt.trim().length < config.minPromptChars) return;
    List<double>? vector;
    try {
      vector = await _embed(prompt);
    } catch (_) {
      return;
    }
    if (vector == null || vector.isEmpty) return;
    _entries.add(_CacheEntry(
      vector: vector,
      answer: answer,
      storedAt: _clock(),
    ));
    _stores++;
    while (_entries.length > (config.maxEntries < 1 ? 1 : config.maxEntries)) {
      _entries.removeAt(0);
      _evictions++;
    }
  }

  /// Statistik bebas-konten untuk snapshot status host (docs/68).
  Map<String, dynamic> stats() => {
        'enabled': config.enabled,
        'entries': _entries.length,
        'hits': _hits,
        'misses': _misses,
        'stores': _stores,
        'evictions': _evictions,
      };

  double _threshold() {
    final t = config.thresholdCosine;
    if (t < 0.5) return 0.5;
    if (t > 1.0) return 1.0;
    return t;
  }

  void _evictExpired(DateTime now) {
    if (config.ttlMinutes <= 0) return;
    final cutoff = now.subtract(Duration(minutes: config.ttlMinutes));
    _entries.removeWhere((e) => e.storedAt.isBefore(cutoff));
  }
}
