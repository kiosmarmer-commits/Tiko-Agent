import 'models.dart';
import 'provenance_trust.dart';

/// Re-ranks memory retrieval hits (PRD 9.1) by blending the original
/// retrieval score with lexical query overlap, stored confidence and
/// provenance trust. Pure and deterministic so tests can assert results.
class MemoryReranker {
  const MemoryReranker({
    this.retrievalWeight = 0.55,
    this.lexicalWeight = 0.25,
    this.confidenceWeight = 0.15,
    this.trustWeight = 0.05,
  });

  final double retrievalWeight;
  final double lexicalWeight;
  final double confidenceWeight;
  final double trustWeight;

  /// Fase 52 — S5 (docs/33 §4): delegasi ke [ProvenanceTrust.trustScore]
  /// dengan urutan docs/33: terbukti-eksekusi > user > trustedConfig >
  /// localFile/web/mcp > memory/agent > unknown.
  double trustScore(Provenance provenance) =>
      ProvenanceTrust.trustScore(provenance);

  /// T2: tokenizer unicode (konsisten dengan FTS agent_memory) — teks
  /// beraksara/CJK tidak lagi menghasilkan lexical overlap 0 diam-diam.
  static Set<String> tokenize(String text) => text
      .toLowerCase()
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((token) => token.isNotEmpty)
      .toSet();

  /// Fraction of query tokens that also appear in [text]; zero when
  /// either side has no usable tokens.
  double lexicalOverlap(String query, String text) {
    final queryTokens = tokenize(query);
    if (queryTokens.isEmpty) return 0;
    final textTokens = tokenize(text);
    if (textTokens.isEmpty) return 0;
    final overlap =
        queryTokens.where((t) => textTokens.contains(t)).length;
    return overlap / queryTokens.length;
  }

  /// Combined 0..1 relevance of [hit] for [query]. [executionProven]
  /// (S5) menaikkan hit ke tier trust tertinggi (bukti evidence ledger).
  double score(String query, MemoryHit hit, {bool executionProven = false}) {
    final weightSum =
        retrievalWeight + lexicalWeight + confidenceWeight + trustWeight;
    if (weightSum <= 0) return hit.score.clamp(0.0, 1.0).toDouble();
    final combined = retrievalWeight * hit.score.clamp(0.0, 1.0) +
        lexicalWeight * lexicalOverlap(query, hit.text) +
        confidenceWeight * hit.confidence.clamp(0.0, 1.0) +
        trustWeight * trustScore(hit.provenance) +
        trustWeight *
            (executionProven
                ? 1.0 - ProvenanceTrust.trustScore(hit.provenance)
                : 0.0);
    return (combined / weightSum).clamp(0.0, 1.0).toDouble();
  }

  /// Stable re-rank: returns up to [topK] hits (all when null), best
  /// first, with [MemoryHit.score] replaced by the combined score. Ties
  /// keep the incoming order. [executionProven] (S5, opsional) menandai
  /// hit yang punya bukti eksekusi di evidence ledger.
  List<MemoryHit> rerank(
    String query,
    List<MemoryHit> hits, {
    int? topK,
    bool Function(MemoryHit hit)? executionProven,
  }) {
    if (hits.isEmpty) return const <MemoryHit>[];
    final scored = <_ScoredHit>[
      for (var i = 0; i < hits.length; i++)
        _ScoredHit(
          score(query, hits[i],
              executionProven: executionProven?.call(hits[i]) ?? false),
          i,
          hits[i],
        ),
    ];
    scored.sort((a, b) {
      final byScore = b.combined.compareTo(a.combined);
      if (byScore != 0) return byScore;
      return a.index.compareTo(b.index);
    });
    var limit = topK ?? scored.length;
    if (limit < 0) limit = 0;
    if (limit > scored.length) limit = scored.length;
    return [
      for (final entry in scored.take(limit))
        MemoryHit(
          id: entry.hit.id,
          text: entry.hit.text,
          score: entry.combined,
          provenance: entry.hit.provenance,
          confidence: entry.hit.confidence,
          state: entry.hit.state,
          ttlDays: entry.hit.ttlDays,
          ownerKey: entry.hit.ownerKey,
          createdAt: entry.hit.createdAt,
        ),
    ];
  }
}

class _ScoredHit {
  const _ScoredHit(this.combined, this.index, this.hit);

  final double combined;
  final int index;
  final MemoryHit hit;
}
