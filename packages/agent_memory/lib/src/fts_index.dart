import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

int _tmpSeq = 0;

/// Portable inverted-index FTS with Okapi BM25 ranking, no native sqlite.
///
/// Scores are normalized relative to the best hit of the query so
/// downstream consumers, such as importance weighting and the reranker
/// clamps, keep a stable scale regardless of corpus size.
class FtsIndex {
  FtsIndex(this.path, {this.k1 = 1.2, this.b = 0.75});

  final String path;

  /// BM25 term-frequency saturation, k1, and length normalization, b.
  final double k1;
  final double b;

  /// term -> docId -> term frequency in that doc.
  final Map<String, Map<String, int>> _postings = {};

  /// docId -> token count, duplicates included.
  final Map<String, int> _docLens = {};

  /// id -> text.
  final Map<String, String> _docs = {};

  /// Snapshot read-only id -> teks dokumen yang sudah dimuat — dipakai
  /// `RagPipeline.restoreChunksFromLexicalIndex()` untuk rehidrasi metadata
  /// chunk pasca-restart (RAG-01).
  Map<String, String> get documents => Map.unmodifiable(_docs);

  Future<void> load() async {
    final f = File(path);
    if (!await f.exists()) return;
    try {
      final json = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final docs = json['docs'] as Map<String, dynamic>? ?? {};
      docs.forEach((k, v) {
        _docs[k] = v as String;
        _index(k, v);
      });
    } catch (e) {
      stderr.writeln('fts_index: load index gagal, mulai kosong: $e');
    }
  }

  Future<void> save() async {
    await File(path).parent.create(recursive: true);
    // Tulis atomik (tmp + rename): crash di tengah tulis tidak boleh
    // meninggalkan index korup yang termuat sebagai kosong diam-diam.
    final tmp = File(
      '$path.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp',
    );
    await tmp.writeAsString(jsonEncode({'docs': _docs}));
    await tmp.rename(path);
  }

  void upsert(String id, String text) {
    // remove old postings
    if (_docs.containsKey(id)) {
      for (final t in _tokens(_docs[id]!)) {
        _postings[t]?.remove(id);
      }
    }
    _docs[id] = text;
    _index(id, text);
  }

  void remove(String id) {
    final text = _docs.remove(id);
    _docLens.remove(id);
    if (text == null) return;
    for (final t in _tokens(text)) {
      final perDoc = _postings[t];
      if (perDoc == null) continue;
      perDoc.remove(id);
      // GC: posting tanpa dokumen tidak boleh menumpuk selamanya.
      if (perDoc.isEmpty) _postings.remove(t);
    }
  }

  /// Okapi BM25 ranking normalized to the best hit. Uses Lucene-style
  /// IDF, always positive, so tiny corpora still rank sensibly. Ties are
  /// broken deterministically by document id.
  List<({String id, String text, double score})> search(
    String query, {
    int k = 8,
  }) {
    final q = _tokens(query);
    if (q.isEmpty || _docs.isEmpty) return [];
    final n = _docs.length;
    var totalLen = 0;
    for (final len in _docLens.values) {
      totalLen += len;
    }
    if (totalLen <= 0) return [];
    final avgdl = totalLen / n;
    final scores = <String, double>{};
    for (final t in q) {
      final postings = _postings[t];
      if (postings == null || postings.isEmpty) continue;
      final df = postings.length;
      final idf = math.log(1.0 + (n - df + 0.5) / (df + 0.5));
      postings.forEach((id, tf) {
        final dl = _docLens[id] ?? 1;
        final norm = 1.0 - b + b * dl / avgdl;
        final gain = tf * (k1 + 1.0) / (tf + k1 * norm);
        scores[id] = (scores[id] ?? 0) + idf * gain;
      });
    }
    if (scores.isEmpty) return [];
    final ranked = scores.entries.toList()
      ..sort((x, y) {
        final byScore = y.value.compareTo(x.value);
        if (byScore != 0) return byScore;
        return x.key.compareTo(y.key);
      });
    final maxScore = ranked.first.value;
    if (maxScore <= 0) return [];
    return ranked.take(k).map((e) {
      final text = _docs[e.key] ?? '';
      return (id: e.key, text: text, score: e.value / maxScore);
    }).toList();
  }

  void _index(String id, String text) {
    final tokens = _tokenList(text);
    _docLens[id] = tokens.length;
    for (final t in tokens) {
      final perDoc = _postings.putIfAbsent(t, () => {});
      perDoc[id] = (perDoc[id] ?? 0) + 1;
    }
  }

  /// Tokenizer unicode-aware: `\w` ASCII-only membuang teks CJK dan aksen
  /// non-Latin sama sekali; [\p{L}\p{N}] dengan flag unicode mempertahankan
  /// huruf/nomer dari skrip mana pun. Token 1 karakter tetap diindeks
  /// (mis. model "C", angka "5") — tantangan kualitas, bukan hilang total.
  ///
  /// T3 — run CJK dipecah jadi bigram (kalimat CJK tidak ber-spasi sehingga
  /// utuh menjadi satu token raksasa yang tak pernah match query satu kata).
  List<String> _tokenList(String s) => [
    for (final t
        in s
            .toLowerCase()
            .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
            .where((t) => t.isNotEmpty))
      ..._expandToken(t),
  ];

  static final RegExp _cjkRun = RegExp(
    '[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\uac00-\ud7af]+',
  );

  static List<String> _expandToken(String token) {
    if (token.isEmpty) return const [];
    if (!_cjkRun.hasMatch(token)) return [token];
    final out = <String>[];
    var start = 0;
    for (final m in _cjkRun.allMatches(token)) {
      if (m.start > start) out.add(token.substring(start, m.start));
      final run = m.group(0)!;
      if (run.length <= 2) {
        out.add(run);
      } else {
        for (var i = 0; i + 2 <= run.length; i++) {
          out.add(run.substring(i, i + 2));
        }
      }
      start = m.end;
    }
    if (start < token.length) out.add(token.substring(start));
    return out;
  }

  Set<String> _tokens(String s) => _tokenList(s).toSet();
}
