// R10 (docs/22 #26) — SPECTER-lite: rerank abstrak hasil pencarian paper
// ilmiah tanpa API key. SPECTER asli (Cohan et al. 2020) butuh model
// citation-informed; versi lite ini memakai pseudo-embedding hashing
// (char n-gram → vektor tetap deterministik) + kemiripan leksikal
// judul/snippet + boost metadata tahun. Semua lokal dan murah.

import 'dart:math' as math;

typedef SpecterHit = ({String title, String url, String content});

/// Reranker SPECTER-lite: gabungan skor leksikal (judul berbobot 2x),
/// cosine hashing n-gram karakter, dan boost tahun terbaru. Deterministik;
/// tidak melakukan jaringan dan tidak mengubah URL.
class SpecterLiteReranker {
  SpecterLiteReranker({this.dimensions = 256, this.ngramN = 4});

  final int dimensions;
  final int ngramN;

  /// Query dan hit dinormalisasi jadi pseudo-embedding signed hashing,
  /// lalu di-skor. Mengembalikan urutan baru (stabil untuk tie).
  List<SpecterHit> rerank(String query, List<SpecterHit> hits) {
    if (query.trim().isEmpty || hits.length < 2) return hits;
    final qVec = _embed(query);
    final nowYear = DateTime.now().toUtc().year;

    final scored = <(SpecterHit, double)>[];
    for (final h in hits) {
      final body = '${h.title} ${h.title} ${_clampText(h.content)}';
      final lex = _lexicalScore(query, body);
      final cos = _cosine(qVec, _embed(body));
      final yearBoost = _yearBoost('$h', nowYear);
      scored.add((h, 0.5 * lex + 0.4 * cos + 0.1 * yearBoost));
    }
    scored.sort((a, b) {
      final byScore = b.$2.compareTo(a.$2);
      if (byScore != 0) return byScore;
      return a.$1.url.compareTo(b.$1.url);
    });
    return [for (final s in scored) s.$1];
  }

  double _lexicalScore(String query, String body) {
    final q = _tokens(query);
    if (q.isEmpty) return 0;
    final d = _tokens(body);
    final inter = q.intersection(d).length;
    return inter / q.length;
  }

  /// Signed hashing trick: setiap n-gram karakter memetakan ke indeks
  /// via FNV-1a, tanda dari bit kedua — vektor tetap, murah, deterministik.
  List<double> _embed(String text) {
    final v = List<double>.filled(dimensions, 0);
    final t = text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length < ngramN) {
      if (t.isNotEmpty) _bump(v, t);
      return v;
    }
    for (var i = 0; i + ngramN <= t.length; i++) {
      _bump(v, t.substring(i, i + ngramN));
    }
    return v;
  }

  void _bump(List<double> v, String gram) {
    var h = 0x811c9dc5;
    for (final c in gram.codeUnits) {
      h ^= c & 0xff;
      h = (h * 0x01000193) & 0xffffffff;
      h ^= c >> 8;
      h = (h * 0x01000193) & 0xffffffff;
    }
    final idx = h % dimensions;
    final sign = (h >>> 16).isOdd ? 1.0 : -1.0;
    v[idx] += sign;
  }

  double _cosine(List<double> a, List<double> b) {
    var dot = 0.0, na = 0.0, nb = 0.0;
    for (var i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      na += a[i] * a[i];
      nb += b[i] * b[i];
    }
    if (na <= 0 || nb <= 0) return 0;
    return dot / (math.sqrt(na) * math.sqrt(nb));
  }

  /// Boost kecil untuk paper terbaru: tahun >= nowYear-2 → 1.0, meluruh
  /// linear hingga 0 pada nowYear-10; tanpa tahun → 0.
  double _yearBoost(String text, int nowYear) {
    final years = RegExp(r'\b(20[0-2][0-9])\b')
        .allMatches(text)
        .map((m) => int.parse(m.group(1)!))
        .toList();
    if (years.isEmpty) return 0;
    final newest = years.reduce(math.max);
    if (newest >= nowYear - 2) return 1.0;
    if (newest <= nowYear - 10) return 0.0;
    return (newest - (nowYear - 10)) / 8.0;
  }

  static String _clampText(String s) {
    s = s.trim();
    return s.length > 400 ? s.substring(0, 400) : s;
  }

  static Set<String> _tokens(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\w\s]', unicode: true), ' ')
      .split(RegExp(r'\s+'))
      .where((t) => t.length > 1)
      .toSet();
}
