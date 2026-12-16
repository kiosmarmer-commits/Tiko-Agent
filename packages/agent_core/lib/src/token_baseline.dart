// R1 (token efficiency): pengukur baseline token skema tool.
//
// Sebelum optimasi (deferred tool loading, filter kategori, dsb.) bisa
// dievaluasi, ukuran konteks `tools/list` harus terukur. Estimator ini
// mengikuti konvensi repo (chars ~/ 4, sama dengan Compactor dan
// context_breakdown) atas payload yang benar-benar dikirim ke model:
// name + description + inputSchema (ToolSpec.toJson).
//
// Angka ini ESTIMASI untuk observability/eval, bukan hitungan tokenizer
// eksak dan BUKAN otoritas gate (sama dengan context_breakdown).
library;

import 'dart:convert';

import 'models.dart';
import 'tiktoken.dart';

/// Estimasi token untuk satu tool dalam payload tools/list.
class ToolTokenEntry {
  const ToolTokenEntry({
    required this.name,
    required this.tokens,
    required this.chars,
  });

  final String name;
  final int tokens;
  final int chars;

  Map<String, dynamic> toJson() => {
        'name': name,
        'tokens': tokens,
        'chars': chars,
      };
}

/// Hasil pengukuran baseline token payload tools untuk sekumpulan tool.
class ToolTokenBaselineResult {
  const ToolTokenBaselineResult({
    required this.toolCount,
    required this.totalTokens,
    required this.totalChars,
    required this.entries,
    required this.top,
  });

  final int toolCount;
  final int totalTokens;
  final int totalChars;

  /// Semua tool terukur, urut abjad (stabil untuk diff/snapshot).
  final List<ToolTokenEntry> entries;

  /// N tool terboros (urut token menurun) — kandidat perapian schema.
  final List<ToolTokenEntry> top;

  /// Rata-rata token per tool (0 bila kosong).
  int get averageTokens =>
      toolCount == 0 ? 0 : (totalTokens / toolCount).round();

  Map<String, dynamic> toJson() => {
        'tool_count': toolCount,
        'total_tokens': totalTokens,
        'total_chars': totalChars,
        'average_tokens': averageTokens,
        'top': [for (final e in top) e.toJson()],
        'entries': [for (final e in entries) e.toJson()],
      };
}

/// Estimator baseline token payload tools/list.
class ToolTokenBaseline {
  const ToolTokenBaseline();

  /// Payload tools yang dikirim ke model: name + description + inputSchema.
  static int estimateTokens(ToolSpec spec) =>
      TokenCounter.count(jsonEncode(spec.toJson()));

  /// Ukur sekumpulan [specs]. Hasil stabil (urut abjad) agar bisa
  /// disnapshot/diff antar-commit.
  ToolTokenBaselineResult measure(
    List<ToolSpec> specs, {
    int topN = 10,
  }) {
    final sorted = [...specs]..sort((a, b) => a.name.compareTo(b.name));
    final entries = <ToolTokenEntry>[];
    var totalChars = 0;
    var totalTokens = 0;
    for (final spec in sorted) {
      final payload = jsonEncode(spec.toJson());
      final chars = payload.length;
      totalChars += chars;
      final tokens = TokenCounter.count(payload);
      totalTokens += tokens;
      entries.add(
        ToolTokenEntry(name: spec.name, tokens: tokens, chars: chars),
      );
    }
    final top = [...entries]..sort((a, b) {
      final byTokens = b.tokens.compareTo(a.tokens);
      return byTokens != 0 ? byTokens : a.name.compareTo(b.name);
    });
    return ToolTokenBaselineResult(
      toolCount: entries.length,
      totalTokens: totalTokens,
      totalChars: totalChars,
      entries: List.unmodifiable(entries),
      top: List.unmodifiable(top.take(topN.clamp(0, top.length))),
    );
  }
}
