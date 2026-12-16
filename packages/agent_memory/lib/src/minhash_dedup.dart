/// Dedup near-duplicate ala **datasketch** (ekzhu/datasketch, docs/103):
/// MinHash signature + LSH banding untuk mendeteksi dokumen yang hampir
/// identik sebelum masuk indeks memori (hemat storage, cegah bias retrieval
/// ke konten duplikat).
///
/// Prinsip additive (docs/18/65):
/// - Default off — pipeline RAG hanya memakai dedup bila host menyuntikkan
///   [MinHashDedup] (knob `rag.dedup`); null = perilaku lama (tanpa dedup).
/// - Deterministik tanpa dependensi: shingle = 3-gram kata, hash FNV-1a,
///   permutasi af `(a·h + b) mod p` dengan bilangan prima tetap.
/// - Fail-open: dokumen pendek (< 3 kata, tak punya shingle) tidak pernah
///   dianggap duplikat.
library;

/// Hasil pemeriksaan duplikat.
class MinHashResult {
  const MinHashResult({
    required this.isDuplicate,
    this.duplicateOf,
    required this.similarity,
  });

  final bool isDuplicate;

  /// Id dokumen kandidat yang paling mirip (null bila tidak ada kandidat).
  final String? duplicateOf;

  /// Estimasi kemiripan Jaccard dari signature (0..1).
  final double similarity;
}

/// Dedup MinHash + LSH (docs/103). Deterministik: urutan iterasi map
/// tidak memengaruhi hasil (kandidat dinilai lewat skor maksimum eksplisit).
class MinHashDedup {
  MinHashDedup({
    this.jaccardThreshold = 0.9,
    this.numPermutations = 64,
    this.rowsPerBand = 4,
  })  : assert(numPermutations > 0 && numPermutations % rowsPerBand == 0,
            'numPermutations harus kelipatan rowsPerBand'),
        assert(jaccardThreshold > 0 && jaccardThreshold <= 1);

  /// Ambang kemiripan Jaccard; >= nilai ini dianggap duplikat.
  final double jaccardThreshold;
  final int numPermutations;
  final int rowsPerBand;

  /// Prima > 2^32 untuk permutasi af (tetap, deterministik).
  static const int _prime = 0xFFFFFFFFFB;

  /// Shingle: 3-gram kata (lowercase). Dokumen < 3 kata → kosong.
  static List<String> shingles(String text) {
    final words = text
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.length < 3) return const [];
    return [
      for (var i = 0; i <= words.length - 3; i++)
        '${words[i]} ${words[i + 1]} ${words[i + 2]}',
    ];
  }

  static int _fnv1a(String s) {
    var hash = 0xcbf29ce484222325;
    for (final code in s.codeUnits) {
      hash ^= code;
      hash = (hash * 0x100000001b3) & 0x7FFFFFFFFFFFFFFF;
    }
    return hash;
  }

  /// Signature MinHash [numPermutations] nilai; dokumen tanpa shingle →
  /// signature kosong.
  List<int> signature(String text) {
    final sh = shingles(text);
    if (sh.isEmpty) return const [];
    final hashes = [for (final s in sh) _fnv1a(s)];
    final out = List<int>.filled(numPermutations, _prime);
    for (var i = 0; i < numPermutations; i++) {
      final a = _coeffA(i);
      final b = _coeffB(i);
      var min = _prime;
      for (final h in hashes) {
        final v = (a * h + b) % _prime;
        if (v < min) min = v;
      }
      out[i] = min;
    }
    return out;
  }

  /// Koefisien permutasi deterministik (dari FNV-1a indeks, bilangan ganjil
  /// agar permutasi af valid).
  int _coeff(List<int> memo, int i, int salt) {
    if (i < memo.length) return memo[i];
    while (memo.length <= i) {
      final j = memo.length;
      var v = _fnv1a('tiko-minhash-$salt-$j') | 1;
      if (v % 2 == 0) v++;
      memo.add(v);
    }
    return memo[i];
  }

  final List<int> _coeffAMemo = [];
  final List<int> _coeffBMemo = [];
  int _coeffA(int i) => _coeff(_coeffAMemo, i, 11);
  int _coeffB(int i) => _coeff(_coeffBMemo, i, 29);

  final Map<String, List<int>> _signatures = {};
  final Map<String, Set<String>> _bands = {};

  /// Estimasi Jaccard dua signature (proporsi baris sama). Signature
  /// kosong → 0.0 (dokumen tanpa shingle tidak dianggap mirip).
  static double similarity(List<int> a, List<int> b) {
    if (a.isEmpty || b.isEmpty || a.length != b.length) return 0.0;
    var same = 0;
    for (var i = 0; i < a.length; i++) {
      if (a[i] == b[i]) same++;
    }
    return same / a.length;
  }

  String _bandKey(List<int> sig, int bandIndex) {
    final start = bandIndex * rowsPerBand;
    final buf = StringBuffer();
    for (var r = start; r < start + rowsPerBand; r++) {
      buf.write(sig[r]);
      buf.write('|');
    }
    return buf.toString();
  }

  /// Daftarkan dokumen [id]. Dokumen pendek (tanpa shingle) tetap
  /// didaftarkan tanpa signature — tidak akan jadi kandidat maupun
  /// duplikat.
  void add(String id, String text) {
    final sig = signature(text);
    _signatures[id] = sig;
    if (sig.isEmpty) return;
    for (var b = 0; b < numPermutations ~/ rowsPerBand; b++) {
      _bands.putIfAbsent(_bandKey(sig, b), () => <String>{}).add(id);
    }
  }

  void remove(String id) {
    final sig = _signatures.remove(id);
    if (sig == null) return;
    if (sig.isEmpty) return;
    for (var b = 0; b < numPermutations ~/ rowsPerBand; b++) {
      final key = _bandKey(sig, b);
      final bucket = _bands[key];
      if (bucket == null) continue;
      bucket.remove(id);
      if (bucket.isEmpty) _bands.remove(key);
    }
  }

  /// Cari duplikat [text] terhadap dokumen terdaftar. Fail-open: tanpa
  /// shingle atau tanpa kandidat LSH → tidak duplikat.
  MinHashResult findDuplicate(String text) {
    final sig = signature(text);
    if (sig.isEmpty) {
      return const MinHashResult(
          isDuplicate: false, similarity: 0.0);
    }
    final candidates = <String>{};
    for (var b = 0; b < numPermutations ~/ rowsPerBand; b++) {
      final bucket = _bands[_bandKey(sig, b)];
      if (bucket != null) candidates.addAll(bucket);
    }
    String? bestId;
    var bestSim = 0.0;
    for (final id in candidates) {
      final sim = similarity(sig, _signatures[id] ?? const []);
      if (sim > bestSim) {
        bestSim = sim;
        bestId = id;
      }
    }
    if (bestId != null && bestSim >= jaccardThreshold) {
      return MinHashResult(
        isDuplicate: true,
        duplicateOf: bestId,
        similarity: bestSim,
      );
    }
    return MinHashResult(
      isDuplicate: false,
      duplicateOf: bestId,
      similarity: bestSim,
    );
  }

  int get size => _signatures.length;

  /// Statistik bebas-konten untuk observability.
  Map<String, dynamic> stats() => {
        'entries': size,
        'num_permutations': numPermutations,
        'rows_per_band': rowsPerBand,
        'threshold': jaccardThreshold,
        'bands': _bands.length,
      };
}
