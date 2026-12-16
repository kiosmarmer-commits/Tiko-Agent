/// Kompresor prompt ala **LLMLingua** (microsoft/llmlingua, docs/102) —
/// proksi deterministik tanpa model: teks dipecah jadi segmen (kalimat),
/// tiap segmen diberi skor kepentingan leksikal, dan hanya segmen paling
/// informatif yang dipertahankan sampai budget token target tercapai.
///
/// Prinsip additive (docs/25/54):
/// - Default off — host memakai kompresor hanya bila knob
///   `rag.context_compression` aktif; null = perilaku lama (teks apa adanya).
/// - Fail-open: teks pendek, hasil kosong, atau skor degenerate → teks
///   asli dikembalikan (kompresi tidak pernah menghilangkan semua isi).
/// - Estimasi token via [TokenCounter] (docs/99) — BPE presisi bila vocab
///   dimuat, heuristik `chars ~/ 4` bila tidak; keduanya deterministik.
library;

import 'tiktoken.dart';

/// Skor kepentingan leksikal satu segmen (deterministik).
class PromptSegmentScore {
  const PromptSegmentScore({
    required this.index,
    required this.tokens,
    required this.uniqueContentTokens,
    required this.score,
  });

  final int index;
  final int tokens;
  final int uniqueContentTokens;

  /// Skor kepentingan: kepadatan informasi = unique content tokens /
  /// total token, dikali log-length agar segmen pendek padat tidak selalu
  /// menang atas segmen panjang informatif.
  final double score;
}

/// Hasil kompresi: teks terkompresi + statistik jujur.
class PromptCompressionResult {
  const PromptCompressionResult({
    required this.text,
    required this.originalTokens,
    required this.compressedTokens,
    required this.segmentsKept,
    required this.segmentsTotal,
    required this.applied,
  });

  final String text;
  final int originalTokens;
  final int compressedTokens;
  final int segmentsKept;
  final int segmentsTotal;

  /// False bila kompresi tidak diterapkan (fail-open — teks asli).
  final bool applied;

  Map<String, dynamic> toJson() => {
        'original_tokens': originalTokens,
        'compressed_tokens': compressedTokens,
        'segments_kept': segmentsKept,
        'segments_total': segmentsTotal,
        'applied': applied,
      };
}

/// Kompresor segment-dropping deterministik (docs/102).
class PromptCompressor {
  PromptCompressor({this.targetRatio = 0.6});

  /// Rasio target panjang terkompresi terhadap asli (0..1]; di-clamp
  /// 0.1..0.9 — 0.9 ke atas praktis tanpa kompresi, di bawah 0.1 terlalu
  /// destruktif untuk konteks referensi.
  final double targetRatio;

  double get clampedRatio {
    final r = targetRatio;
    if (r < 0.1) return 0.1;
    if (r > 0.9) return 0.9;
    return r;
  }

  /// Kompresi [text]. Segmen (kalimat) diberi skor kepentingan leksikal,
  /// dipilih greedy dari skor tertinggi sampai budget token
  /// `targetRatio × original`, lalu disusun ulang sesuai urutan asli.
  /// Fail-open: teks <= 1 segmen, budget >= asli, atau hasil kosong →
  /// teks asli ([PromptCompressionResult.applied] = false).
  PromptCompressionResult compress(String text) {
    final originalTokens = TokenCounter.count(text);
    final segments = _segments(text);
    if (segments.length <= 1 || originalTokens <= 0) {
      return PromptCompressionResult(
        text: text,
        originalTokens: originalTokens,
        compressedTokens: originalTokens,
        segmentsKept: segments.length,
        segmentsTotal: segments.length,
        applied: false,
      );
    }
    final budget = (clampedRatio * originalTokens).floor();
    if (budget >= originalTokens) {
      return PromptCompressionResult(
        text: text,
        originalTokens: originalTokens,
        compressedTokens: originalTokens,
        segmentsKept: segments.length,
        segmentsTotal: segments.length,
        applied: false,
      );
    }
    final scored = <PromptSegmentScore>[];
    for (var i = 0; i < segments.length; i++) {
      scored.add(_scoreSegment(i, segments[i]));
    }
    final order = [for (var i = 0; i < scored.length; i++) i]
      ..sort((a, b) {
        final byScore = scored[b].score.compareTo(scored[a].score);
        if (byScore != 0) return byScore;
        return a.compareTo(b);
      });
    final kept = <int>{};
    var used = 0;
    // Pass 1 (skor tertinggi dulu): hanya ambil segmen yang muat dalam
    // budget — segmen besar ber-skor tinggi tidak menghalangi banyak
    // segmen kecil ber-skor sedang.
    for (final idx in order) {
      final tokens = scored[idx].tokens;
      if (used + tokens > budget) continue;
      kept.add(idx);
      used += tokens;
    }
    // Fail-open non-kosong: tak ada yang muat (semua segmen lebih besar
    // dari budget) → pertahankan segmen ber-skor tertinggi.
    if (kept.isEmpty) {
      kept.add(order.first);
      used = scored[order.first].tokens;
    }
    if (kept.isEmpty || kept.length == segments.length) {
      return PromptCompressionResult(
        text: text,
        originalTokens: originalTokens,
        compressedTokens: originalTokens,
        segmentsKept: segments.length,
        segmentsTotal: segments.length,
        applied: false,
      );
    }
    final buffer = StringBuffer();
    for (final idx in [for (var i = 0; i < segments.length; i++) i]) {
      if (!kept.contains(idx)) continue;
      final seg = segments[idx].trim();
      if (seg.isEmpty) continue;
      if (buffer.isNotEmpty) buffer.write(' ');
      buffer.write(seg);
    }
    final compressed = buffer.toString();
    if (compressed.trim().isEmpty) {
      return PromptCompressionResult(
        text: text,
        originalTokens: originalTokens,
        compressedTokens: originalTokens,
        segmentsKept: segments.length,
        segmentsTotal: segments.length,
        applied: false,
      );
    }
    return PromptCompressionResult(
      text: compressed,
      originalTokens: originalTokens,
      compressedTokens: TokenCounter.count(compressed),
      segmentsKept: kept.length,
      segmentsTotal: segments.length,
      applied: true,
    );
  }

  /// Pecah teks jadi segmen kalimat (batas `.!?;\n`) — cukup untuk
  /// proksi LLMLingua, konsisten dengan pola docs/101.
  static List<String> _segments(String text) {
    final parts = text
        .split(RegExp(r'(?<=[.!?;\n])\s+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    return parts.isEmpty && text.trim().isNotEmpty ? [text.trim()] : parts;
  }

  /// Skor kepentingan segmen: kepadatan token isi (bukan stopword, >= 3
  /// char) dengan bobot panjang log — segmen pendek padat dan segmen
  /// panjang informatif setara.
  PromptSegmentScore _scoreSegment(int index, String segment) {
    final tokens = TokenCounter.count(segment);
    final words = segment
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length >= 3 && !_stopwords.contains(w))
        .toSet();
    final unique = words.length;
    final density = tokens <= 0 ? 0.0 : unique / tokens;
    final lengthWeight = 1.0 + (tokens <= 0 ? 0.0 : _log2(tokens + 1) / 10);
    return PromptSegmentScore(
      index: index,
      tokens: tokens,
      uniqueContentTokens: unique,
      score: density * lengthWeight,
    );
  }

  static double _log2(num x) {
    var result = 0.0;
    var value = x.toDouble();
    while (value >= 2) {
      value /= 2;
      result++;
    }
    return result;
  }

  /// Stopword konsisten dengan set kata-isi Tiko (docs/68/101).
  static const _stopwords = {
    'yang', 'di', 'ke', 'dari', 'untuk', 'dan', 'atau', 'itu', 'dengan',
    'pada', 'adalah', 'juga', 'akan', 'tidak', 'bisa', 'apa', 'bagaimana',
    'the', 'a', 'an', 'of', 'to', 'and', 'or', 'is', 'are', 'in', 'on',
    'was', 'were', 'for', 'by', 'as', 'at', 'be', 'this', 'that', 'not',
  };
}
