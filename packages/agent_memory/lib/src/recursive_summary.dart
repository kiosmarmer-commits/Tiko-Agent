import 'package:agent_core/agent_core.dart';

/// Fase 3 — ringkasan rekursif sesi panjang (arXiv 2308.15022, "Recursively
/// Summarizing Enables Long-Term Dialogue Memory").
///
/// Satu pass ringkasan LLM (ala `Compactor`) membuang detail saat transkrip
/// jauh melampaui budget ringkasan: rasio kompresi tinggi memaksa ringkasan
/// jadi terlalu kasar. Paper menunjukkan pendekatan **rekursif** — pecah
/// transkrip jadi chunk, ringkas tiap chunk, lalu ringkas ulang hasilnya
/// berlapis sampai muat — mempertahankan jauh lebih banyak detail penting
/// karena tiap pass hanya harus kompresi ~chunk-budget : target.
///
/// Konvensi repo:
/// - Deterministik tanpa LLM: tanpa [SummaryFn], dipakai fallback **ekstraktif
///   TF-salience** (kalimat dengan bobot term-frequency tertinggi, urutan
///   asli dipertahankan) — ringkasan selalu di-grounding pada teks sumber.
/// - Fail-closed: transkrip kosong → ringkasan kosong + laporan jujur;
///   [SummaryFn] yang melempar → fallback ekstraktif untuk layer itu.
/// - Tanpa dependensi baru (TokenCounter dari agent_core sudah ada).
typedef SummaryFn = Future<String> Function(String text, int depth);

/// Laporan ringkasan rekursif; serializable dan jujur.
class RecursiveSummaryReport {
  const RecursiveSummaryReport({
    required this.summary,
    required this.depth,
    required this.nodesPerLayer,
    required this.chunksIn,
    required this.tokensIn,
    required this.tokensOut,
    required this.usedLlm,
    this.errors = const <int>[],
  });

  final String summary;

  /// Kedalaman rekursi terpakai (0 = transkrip sudah muat, tanpa ringkasan).
  final int depth;

  /// Jumlah node (ringkasan) per layer, dari layer bawah.
  final List<int> nodesPerLayer;

  /// Jumlah chunk layer terbawah.
  final int chunksIn;
  final int tokensIn;
  final int tokensOut;

  /// True bila minimal satu layer diringkas dengan LLM.
  final bool usedLlm;

  /// Index chunk/layer yang gagal via LLM dan jatuh ke fallback ekstraktif.
  final List<int> errors;

  Map<String, dynamic> toJson() => {
    'depth': depth,
    'nodes_per_layer': nodesPerLayer,
    'chunks_in': chunksIn,
    'tokens_in': tokensIn,
    'tokens_out': tokensOut,
    'used_llm': usedLlm,
    if (errors.isNotEmpty) 'errors': errors,
  };
}

class RecursiveSummarizer {
  RecursiveSummarizer({
    this.llm,
    this.chunkTokenBudget = 900,
    this.targetTokenBudget = 400,
    this.maxDepth = 3,
  }) : assert(chunkTokenBudget >= 100),
       assert(targetTokenBudget >= 50),
       assert(maxDepth >= 1);

  /// Pemeringkas opsional (LLM kecil). Null → ekstraktif deterministik.
  final SummaryFn? llm;
  final int chunkTokenBudget;
  final int targetTokenBudget;
  final int maxDepth;

  /// Ringkas transkrip secara rekursif sampai ≤ [targetTokenBudget] atau
  /// [maxDepth] tercapai. Tidak pernah melempar.
  Future<RecursiveSummaryReport> summarize(String transcript) async {
    final clean = transcript.trim();
    if (clean.isEmpty) {
      return const RecursiveSummaryReport(
        summary: '',
        depth: 0,
        nodesPerLayer: <int>[],
        chunksIn: 0,
        tokensIn: 0,
        tokensOut: 0,
        usedLlm: false,
      );
    }
    final tokensIn = TokenCounter.count(clean);
    if (tokensIn <= targetTokenBudget) {
      return RecursiveSummaryReport(
        summary: clean,
        depth: 0,
        nodesPerLayer: [1],
        chunksIn: 1,
        tokensIn: tokensIn,
        tokensOut: tokensIn,
        usedLlm: false,
      );
    }

    var layer = _chunks(clean, chunkTokenBudget);
    final nodesPerLayer = <int>[layer.length];
    final errors = <int>[];
    var usedLlm = false;
    var depth = 0;

    while (depth < maxDepth) {
      depth++;
      // Re-chunk layer sebelum tiap pass: hasil ringkasan layer sebelumnya
      // digabung lalu dipecah ulang per chunk-budget, sehingga jumlah node
      // menyusut geometris per kedalaman (konvergen).
      final pieces = layer.length == 1
          ? [layer.first]
          : _chunks(layer.join('\n'), chunkTokenBudget);
      final next = <String>[];
      for (var i = 0; i < pieces.length; i++) {
        final piece = pieces[i];
        var text = '';
        if (llm != null) {
          try {
            text = (await llm!(piece, depth)).trim();
            usedLlm = true;
          } catch (_) {
            errors.add(i);
          }
        }
        if (text.isEmpty) {
          text = extractiveSummary(piece, targetTokenBudget);
        }
        if (text.isNotEmpty) next.add(text);
      }
      if (next.isEmpty) {
        // Semua ringkasan gagal — jangan kembalikan kosong di tengah jalan;
        // ekstraktif atas layer penuh sebagai jaring pengaman terakhir.
        next.add(extractiveSummary(layer.join('\n'), targetTokenBudget));
      }
      layer = next;
      nodesPerLayer.add(layer.length);
      final total = layer.fold<int>(0, (a, s) => a + TokenCounter.count(s));
      if (layer.length == 1 && total <= targetTokenBudget) break;
    }

    var summary = layer.join('\n\n').trim();
    // Penjepit akhir: bila setelah maxDepth masih melebihi target (rekursi
    // dibatasi), satu pass ekstraktif terakhir menjamin output ringkas.
    if (TokenCounter.count(summary) > targetTokenBudget) {
      summary = extractiveSummary(summary, targetTokenBudget);
    }
    return RecursiveSummaryReport(
      summary: summary,
      depth: depth,
      nodesPerLayer: nodesPerLayer,
      chunksIn: nodesPerLayer.first,
      tokensIn: tokensIn,
      tokensOut: TokenCounter.count(summary),
      usedLlm: usedLlm,
      errors: errors,
    );
  }

  /// Pecah teks jadi chunk ≤ [budgetTokens] di batas kalimat/baris terdekat.
  /// Deterministik; chunk kosong tidak ada; chunk over-size tunggal (satu
  /// kalimat lebih panjang dari budget) dipotong keras.
  List<String> _chunks(String text, int budgetTokens) {
    final sentences = _sentences(text);
    final out = <String>[];
    final buf = StringBuffer();
    var bufTokens = 0;
    for (final s in sentences) {
      var piece = s;
      var t = TokenCounter.count(piece);
      if (t > budgetTokens) {
        piece = _clipTokens(piece, budgetTokens);
        t = TokenCounter.count(piece);
      }
      if (bufTokens > 0 && bufTokens + t > budgetTokens) {
        out.add(buf.toString().trim());
        buf.clear();
        bufTokens = 0;
      }
      if (buf.isNotEmpty) buf.write(' ');
      buf.write(piece);
      bufTokens += t;
    }
    final last = buf.toString().trim();
    if (last.isNotEmpty) out.add(last);
    return out;
  }

  static List<String> _sentences(String text) {
    final lines = text
        .split(RegExp(r'\n+'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    final out = <String>[];
    for (final line in lines) {
      final parts = line
          .split(RegExp(r'(?<=[.!?])\s+'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      if (parts.isEmpty) {
        out.add(line);
      } else {
        out.addAll(parts);
      }
    }
    return out.isEmpty ? [text.trim()] : out;
  }

  static String _clipTokens(String s, int maxTokens) {
    final words = s.split(RegExp(r'\s+'));
    final buf = StringBuffer();
    var tokens = 0;
    for (final w in words) {
      final t = TokenCounter.count(w) + 1;
      if (tokens + t > maxTokens) break;
      if (buf.isNotEmpty) buf.write(' ');
      buf.write(w);
      tokens += t;
    }
    var out = buf.toString();
    if (out.length < s.trim().length) out = '$out…';
    return out;
  }

  /// Fallback ekstraktif deterministik: pilih kalimat dengan skor
  /// term-frequency paling tinggi (normalisasi panjang), urutan asli
  /// dipertahankan, sampai budget token. Tanpa LLM, tanpa jaringan.
  static String extractiveSummary(String text, int budgetTokens) {
    final sentences = _sentences(text);
    if (sentences.isEmpty) return '';
    final tf = <String, int>{};
    for (final s in sentences) {
      for (final tok in _tokens(s)) {
        tf[tok] = (tf[tok] ?? 0) + 1;
      }
    }
    double score(String s) {
      final toks = _tokens(s);
      if (toks.isEmpty) return 0;
      var sum = 0;
      for (final t in toks) {
        sum += tf[t] ?? 0;
      }
      return sum / toks.length;
    }

    final ranked = List.generate(sentences.length, (i) => i)
      ..sort((a, b) {
        final byScore = score(sentences[b]).compareTo(score(sentences[a]));
        if (byScore != 0) return byScore;
        return a.compareTo(b);
      });
    final picked = <int>[];
    var tokens = 0;
    for (final i in ranked) {
      final t = TokenCounter.count(sentences[i]);
      if (tokens + t > budgetTokens) continue;
      picked.add(i);
      tokens += t;
    }
    if (picked.isEmpty && sentences.isNotEmpty) {
      picked.add(ranked.first);
    }
    picked.sort();
    return picked.map((i) => sentences[i]).join(' ');
  }

  static final RegExp _wordPattern = RegExp(r'[a-z0-9]+');

  static List<String> _tokens(String s) => _wordPattern
      .allMatches(s.toLowerCase())
      .map((m) => m.group(0)!)
      .where((t) => t.length >= 2)
      .toList();
}
