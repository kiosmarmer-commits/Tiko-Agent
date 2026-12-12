import 'models.dart';

/// GAP-1 (docs/42): akuntansi token prompt-cache provider-side.
///
/// Provider melaporkan token cache (OpenAI [prompt_tokens_details]
/// .cached_tokens, Anthropic cache_read_input_tokens / cache_creation_input_tokens)
/// pada usage, tetapi Tiko sebelumnya tidak pernah mencatatnya: biaya nyata
/// turn dengan prompt cache panas bisa jauh lebih murah daripada estimasi
/// list-price. Modul ini additive dan fail-open: tidak mengubah perilaku
/// turn, hanya mencatat. Wiring: [AgentLoop.cacheAccountant] (opsional;
/// null = off). Konvensi [TokenUsage.cacheRead]/[cacheWrite]: token cache
/// DIANGGAP BAGIAN dari prompt tokens (konvensi OpenAI).
class CacheLedgerEntry {
  CacheLedgerEntry({required this.model});

  final String model;
  int requests = 0;
  int promptTokens = 0;
  int completionTokens = 0;
  int cacheReadTokens = 0;
  int cacheWriteTokens = 0;

  /// Respons dengan cache read > 0 (prefix cache panas di provider).
  int cacheHits = 0;

  /// Rasio cache read terhadap prompt token entri ini (0..1).
  double get hitRate => promptTokens <= 0 ? 0 : cacheReadTokens / promptTokens;

  Map<String, dynamic> toJson() => {
        'model': model,
        'requests': requests,
        'prompt_tokens': promptTokens,
        'completion_tokens': completionTokens,
        'cache_read_tokens': cacheReadTokens,
        'cache_write_tokens': cacheWriteTokens,
        'cache_hits': cacheHits,
        'hit_rate': double.parse(hitRate.toStringAsFixed(4)),
      };
}

/// Akumulator cache token per model. Never-raises terhadap data aneh:
/// usage tanpa cache tetap tercatat sebagai request tanpa hit.
class CacheAccountant {
  final Map<String, CacheLedgerEntry> _entries = {};

  void record({required String model, required TokenUsage usage}) {
    final key = model.trim().isEmpty ? 'unknown' : model.trim();
    final e = _entries.putIfAbsent(key, () => CacheLedgerEntry(model: key));
    e.requests++;
    e.promptTokens += usage.prompt;
    e.completionTokens += usage.completion;
    e.cacheReadTokens += usage.cacheRead;
    e.cacheWriteTokens += usage.cacheWrite;
    if (usage.cacheRead > 0) e.cacheHits++;
  }

  CacheLedgerEntry? entryFor(String model) => _entries[model.trim()];

  /// Hit-rate cache agregat seluruh model (0 bila tanpa data).
  double get aggregateHitRate {
    var prompt = 0;
    var read = 0;
    for (final e in _entries.values) {
      prompt += e.promptTokens;
      read += e.cacheReadTokens;
    }
    return prompt <= 0 ? 0 : read / prompt;
  }

  Map<String, dynamic> snapshot() => {
        'aggregate_hit_rate': double.parse(aggregateHitRate.toStringAsFixed(4)),
        'by_model': {
          for (final e in _entries.values) e.model: e.toJson(),
        },
      };

  void reset() => _entries.clear();
}
