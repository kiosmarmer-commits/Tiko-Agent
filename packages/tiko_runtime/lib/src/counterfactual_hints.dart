/// Fase 52 — S6 hint kontrafaktual dari kegagalan (docs/33 §4): dari entri
/// [ErrorMemoryStore] (signature error + cause + fix yang terbukti bekerja),
/// turunkan hint retrieval berkondisi deterministik — satu kalimat
/// "Sebelum melakukan X, cek dulu: Y" — yang di-inject ke system prompt via
/// jalur error-recall yang sudah ada.
///
/// Mode heuristik murni (tanpa LLM): pemicu kondisi = kemiripan token
/// signature (Jaccard, metode sama dengan lookup F3) antara permintaan user
/// dan entri error. Cap ketat per hint dan per blok; never-raises.
library;

import 'package:agent_tools/agent_tools.dart';

class CounterfactualHintEngine {
  CounterfactualHintEngine({
    required ErrorMemoryStore store,
    this.maxHints = 2,
    this.maxHintChars = 200,
    this.maxBlockChars = 700,
    this.threshold = 0.15,
  }) : _store = store;

  final ErrorMemoryStore _store;
  final int maxHints;
  final int maxHintChars;
  final int maxBlockChars;

  /// Kemiripan token minimum agar entri dianggap relevan dengan permintaan.
  final double threshold;

  /// Blok hint untuk [query]; null bila tidak ada entri yang cocok atau
  /// tidak ada pasangan cause+fix yang layak. Best-effort: kegagalan store
  /// menghasilkan null, bukan exception.
  Future<String?> hintBlockFor(String query) async {
    try {
      final entries = await _store.entries();
      if (entries.isEmpty) return null;
      final queryTokens = ErrorMemoryStore.signatureTokens(
        ErrorMemoryStore.normalize(query),
      );
      if (queryTokens.isEmpty) return null;
      final scored = <(double, int, ErrorMemoryEntry)>[];
      var index = 0;
      for (final e in entries) {
        final cause = e.cause.trim();
        final fix = e.fix.trim();
        if (cause.isEmpty || fix.isEmpty) continue;
        if (e.tokens.isEmpty) continue;
        final union = queryTokens.union(e.tokens).length;
        if (union == 0) continue;
        final sim = queryTokens.intersection(e.tokens).length / union;
        if (sim < threshold) continue;
        scored.add((sim, index++, e));
      }
      if (scored.isEmpty) return null;
      scored.sort((a, b) {
        final bySim = b.$1.compareTo(a.$1);
        if (bySim != 0) return bySim;
        return a.$2.compareTo(b.$2);
      });
      final buf = StringBuffer(
          '[HINT KONTRAFAKTUAL — pelajaran berkondisi dari kegagalan serupa]');
      var used = buf.length;
      var count = 0;
      for (final (_, _, e) in scored) {
        if (count >= maxHints) break;
        final line = _oneLine(
          'Sebelum melakukan ${e.cause.trim()}, cek dulu: ${e.fix.trim()}',
          maxHintChars,
        );
        if (used + line.length + 3 > maxBlockChars) break;
        buf.write('\n- ');
        buf.write(line);
        used += line.length + 3;
        count += 1;
      }
      return count == 0 ? null : buf.toString();
    } catch (_) {
      return null;
    }
  }
}

String _oneLine(String s, int max) {
  final flat = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return flat.length > max ? '${flat.substring(0, max)}…' : flat;
}
