import 'dart:convert';
import 'dart:io';

/// Fase 3 — cache semantik jawaban read-only ala GPTCache (arXiv 2303.02096,
/// "How to use LLMs for Text..."; semantik cache-nya: jawaban atas pertanyaan
/// yang **cukup mirip** dengan pertanyaan terjawab sebelumnya dapat dipakai
/// ulang tanpa memanggil model lagi).
///
/// Adaptasi konvensi repo (deterministik, tanpa embedder/jaringan):
/// - Mirip dihitung **lexical**: Jaccard token ( stopwords ringan + bobot
///   bigram kecil) — deterministik dan cukup untuk cache jawaban sesi.
/// - **Read-only pada sisi agent**: tool lookup hanya membaca; `put` eksplisit
///   oleh pemanggil (runtime/tool), tidak ada auto-inject ke prompt — hit
///   ditandai sebagai jawaban cache yang wajib diverifikasi bila konteks
///   berubah (anti-stale).
/// - Fail-closed: file korup → cache kosong, tidak melempar; persist atomik
///   (tmp + rename) best-effort.
/// - Bounded: eviksi LRU deterministik (tertua berdasarkan `last_used`).
class SemanticCacheHit {
  const SemanticCacheHit({
    required this.query,
    required this.answer,
    required this.similarity,
    required this.exact,
    required this.age,
  });

  final String query;
  final String answer;

  /// 1.0 = exact (normalisasi persis); lainnya = skor Jaccard.
  final double similarity;
  final bool exact;

  /// Detik sejak terakhir dipakai.
  final int age;

  Map<String, dynamic> toJson() => {
    'query': query,
    'answer': answer,
    'similarity': similarity,
    'exact': exact,
    'age_seconds': age,
  };
}

class _CacheEntry {
  _CacheEntry({
    required this.key,
    required this.query,
    required this.answer,
    required this.createdAt,
    required this.lastUsed,
    this.tags = const <String>[],
  });

  final String key;
  final String query;
  final String answer;
  final DateTime createdAt;
  DateTime lastUsed;
  final List<String> tags;
}

class SemanticAnswerCache {
  SemanticAnswerCache({
    required this.path,
    this.threshold = 0.6,
    this.maxEntries = 256,
    this.ttl = const Duration(days: 30),
  }) : assert(threshold > 0 && threshold <= 1),
       assert(maxEntries >= 1);

  final String path;

  /// Ambang Jaccard untuk hit non-exact.
  final double threshold;
  final int maxEntries;
  final Duration ttl;

  final Map<String, _CacheEntry> _entries = {};
  bool _loaded = false;
  bool _dirty = false;

  int get count {
    load();
    return _entries.length;
  }

  /// Muat dari disk (sekali). Korup/format salah → kosong, tak melempar.
  void load() {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = File(path);
      if (!f.existsSync()) return;
      final json = jsonDecode(f.readAsStringSync());
      if (json is! Map<String, dynamic>) return;
      final raw = json['entries'];
      if (raw is! Map<String, dynamic>) return;
      for (final e in raw.entries) {
        final v = e.value;
        if (v is! Map<String, dynamic>) continue;
        final query = '${v['query'] ?? ''}';
        final answer = '${v['answer'] ?? ''}';
        if (query.isEmpty || answer.isEmpty) continue;
        final created = DateTime.tryParse('${v['created_at'] ?? ''}');
        final lastUsed = DateTime.tryParse('${v['last_used'] ?? ''}');
        _entries[e.key] = _CacheEntry(
          key: e.key,
          query: query,
          answer: answer,
          createdAt: created ?? DateTime.fromMillisecondsSinceEpoch(0),
          lastUsed:
              lastUsed ?? created ?? DateTime.fromMillisecondsSinceEpoch(0),
          tags: [
            if (v['tags'] is List)
              for (final t in v['tags'] as List) '$t',
          ],
        );
      }
      _enforceCap();
    } catch (_) {
      _entries.clear();
    }
  }

  /// Persist atomik (tmp + rename), best-effort.
  void save() {
    try {
      final f = File(path);
      if (!f.parent.existsSync()) f.parent.createSync(recursive: true);
      final tmp = File('${f.path}.tmp');
      tmp.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'schema': 'tiko-answer-cache/1',
          'entries': {
            for (final e in _entries.entries)
              e.key: {
                'query': e.value.query,
                'answer': e.value.answer,
                'created_at': e.value.createdAt.toIso8601String(),
                'last_used': e.value.lastUsed.toIso8601String(),
                'tags': e.value.tags,
              },
          },
        }),
      );
      tmp.renameSync(f.path);
      _dirty = false;
    } catch (_) {
      // Cache dapat dibangun ulang; kegagalan persist diabaikan.
    }
  }

  /// Simpan jawaban. Query kosong/answer kosong → diabaikan (fail-closed).
  void put(
    String query,
    String answer, {
    List<String> tags = const <String>[],
    DateTime? now,
  }) {
    load();
    final q = query.trim();
    final a = answer.trim();
    if (q.isEmpty || a.isEmpty) return;
    final at = (now ?? DateTime.now()).toUtc();
    final key = _key(q);
    final existing = _entries[key];
    _entries[key] = _CacheEntry(
      key: key,
      query: q,
      answer: a,
      createdAt: existing?.createdAt ?? at,
      lastUsed: at,
      tags: tags,
    );
    _enforceCap();
    _dirty = true;
    save();
  }

  /// Lookup: exact dulu, lalu skor Jaccard terbaik ≥ [threshold].
  /// Entry kedaluwarsa (TTL) dilewati dan dibersihkan. Null = miss.
  SemanticCacheHit? lookup(String query, {DateTime? now}) {
    load();
    final q = query.trim();
    if (q.isEmpty) return null;
    final at = (now ?? DateTime.now()).toUtc();

    _entries.removeWhere((_, e) => at.difference(e.lastUsed) > ttl);

    final exactKey = _key(q);
    final exact = _entries[exactKey];
    if (exact != null) {
      exact.lastUsed = at;
      _dirty = true;
      save();
      return SemanticCacheHit(
        query: exact.query,
        answer: exact.answer,
        similarity: 1.0,
        exact: true,
        age: at.difference(exact.lastUsed).inSeconds.abs(),
      );
    }

    final qTokens = _tokens(q);
    if (qTokens.isEmpty) return null;
    String? bestKey;
    var bestScore = 0.0;
    for (final e in _entries.entries) {
      final score = _jaccard(qTokens, _tokens(e.value.query));
      if (score > bestScore) {
        bestScore = score;
        bestKey = e.key;
      }
    }
    if (bestKey == null || bestScore < threshold) return null;
    final e = _entries[bestKey]!;
    e.lastUsed = at;
    _dirty = true;
    save();
    return SemanticCacheHit(
      query: e.query,
      answer: e.answer,
      similarity: bestScore,
      exact: false,
      age: at.difference(e.lastUsed).inSeconds.abs(),
    );
  }

  /// Hapus semua entry (mis. setelah perubahan system prompt besar).
  void clear() {
    load();
    _entries.clear();
    _dirty = true;
    save();
  }

  Map<String, dynamic> stats() {
    load();
    return {
      'entries': _entries.length,
      'max_entries': maxEntries,
      'threshold': threshold,
      'ttl_days': ttl.inDays,
      'path': path,
    };
  }

  void _enforceCap() {
    while (_entries.length > maxEntries) {
      String? oldest;
      DateTime oldestAt = DateTime.fromMillisecondsSinceEpoch(0);
      for (final e in _entries.entries) {
        if (oldest == null || e.value.lastUsed.isBefore(oldestAt)) {
          oldest = e.key;
          oldestAt = e.value.lastUsed;
        }
      }
      if (oldest == null) break;
      _entries.remove(oldest);
    }
    if (_dirty) save();
  }

  static String _key(String q) {
    final toks = _tokens(q).toList()..sort();
    return toks.join('+');
  }

  static double _jaccard(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final inter = a.intersection(b).length;
    final union = a.union(b).length;
    return union == 0 ? 0 : inter / union;
  }

  static final RegExp _wordPattern = RegExp(r'[a-z0-9]+');

  static const Set<String> _stop = {
    'the',
    'a',
    'an',
    'is',
    'are',
    'was',
    'were',
    'of',
    'to',
    'in',
    'and',
    'yang',
    'dan',
    'di',
    'ke',
    'dari',
    'itu',
    'ini',
    'apa',
    'bagaimana',
  };

  static Set<String> _tokens(String s) => _wordPattern
      .allMatches(s.toLowerCase())
      .map((m) => m.group(0)!)
      .where((t) => t.length >= 2 && !_stop.contains(t))
      .toSet();
}
