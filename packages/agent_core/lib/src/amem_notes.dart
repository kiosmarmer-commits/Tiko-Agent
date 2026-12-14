/// A-Mem (Agentic Memory, arXiv 2502.12110) di atas layer memori Tiko:
/// catatan yang menyusun dirinya sendiri (self-organizing).
///
/// Empat mekanisme inti A-Mem, semuanya deterministik (tanpa LLM —
/// deterministik sesuai konvensi repo; embedding opsional di luar modul):
///
/// 1. **Keyword generation** — tokenizer kata + stoplist ID/EN kecil.
/// 2. **Contextual description** — kalimat pertama konten (ter-clip).
/// 3. **Link generation** — similarity Jaccard token antar catatan;
///    di atas threshold → tautan dua arah dengan skor.
/// 4. **Note evolution** — catatan sangat mirip (> [evolveThreshold])
///    TIDAK menjadi entri baru: melainkan memperkaya catatan lama
///    (gabung keyword/tag, naikkan evolution count, simpan riwayat).
///
/// Retrieval memakai graph traversal satu hop: skor langsung + bonus
/// tetangga ([neighborBonus] × skor tetangga terbaik) — meniru level
/// retrieval A-Mem yang menelusuri tautan antar-catatan.
///
/// Semantik opsional (docs/70 §3 tindak lanjut): bila [AmemMemory.embed]
/// disuplai (dari `memory.embed`, fail-closed bila off), similarity
/// antar-catatan = 0.5 × Jaccard keyword + 0.5 × cosine embedding —
/// sinonim/parafrase kini bisa bertaut. Tanpa embedder perilaku lama
/// (Jaccard literal) tetap utuh — fallback deterministik.
library;

import 'dart:math' as math;

/// Satu catatan A-Mem.
class AmemNote {
  AmemNote({
    required this.id,
    required this.content,
    required this.context,
    required this.keywords,
    required this.tags,
    required this.createdAt,
    required this.updatedAt,
    Map<String, double>? links,
    this.evolutionCount = 0,
    this.history = const [],
    this.vector,
  }) : links = links ?? <String, double>{};

  final String id;
  String content;

  /// Deskripsi kontekstual (kalimat pertama, ter-clip).
  String context;
  Set<String> keywords;
  Set<String> tags;

  /// id tetangga → skor tautan (Jaccard saat dibentuk).
  Map<String, double> links;
  int evolutionCount;

  /// Ringkasan evolusi (maks [maxHistoryEntries] terakhir).
  List<String> history;

  DateTime createdAt;
  DateTime updatedAt;

  /// Vektor embedding konten (opsional; terisi bila embedder disuplai).
  /// Dipersist agar load tidak harus re-embed seluruh graph.
  List<double>? vector;

  static const int maxHistoryEntries = 8;

  Map<String, dynamic> toJson() => {
        'id': id,
        'content': content,
        'context': context,
        'keywords': keywords.toList(),
        'tags': tags.toList(),
        'links': links,
        'evolution_count': evolutionCount,
        'history': history,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        if (vector != null) 'vector': vector,
      };

  factory AmemNote.fromJson(Map<String, dynamic> json) => AmemNote(
        id: '${json['id']}',
        content: '${json['content'] ?? ''}',
        context: '${json['context'] ?? ''}',
        keywords:
            ((json['keywords'] as List?) ?? const []).map((k) => '$k').toSet(),
        tags: ((json['tags'] as List?) ?? const []).map((t) => '$t').toSet(),
        links: ((json['links'] as Map?) ?? const {}).map(
          (k, v) => MapEntry('$k', (v as num).toDouble()),
        ),
        evolutionCount: json['evolution_count'] is int
            ? json['evolution_count'] as int
            : 0,
        history: ((json['history'] as List?) ?? const [])
            .map((h) => '$h')
            .toList(),
        createdAt: DateTime.tryParse('${json['created_at']}') ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        updatedAt: DateTime.tryParse('${json['updated_at']}') ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        vector: json['vector'] is List
            ? (json['vector'] as List)
                .whereType<num>()
                .map((v) => v.toDouble())
                .toList()
            : null,
      );
}

/// Hasil retrieval A-Mem.
class AmemHit {
  const AmemHit({
    required this.note,
    required this.score,
    required this.direct,
    required this.viaLink,
  });

  final AmemNote note;

  /// Skor akhir = direct + neighborBonus × viaLink.
  final double score;
  final double direct;
  final double viaLink;
}

/// Hasil operasi [AmemMemory.add].
class AmemAddOutcome {
  const AmemAddOutcome({
    required this.note,
    required this.evolvedFromId,
    required this.linkedIds,
  });

  /// null bila catatan lama di-evolve.
  final AmemNote? note;
  final String? evolvedFromId;
  final List<String> linkedIds;
}

/// Graph catatan A-Mem, persisten via JSON, deterministik.
class AmemMemory {
  AmemMemory({
    this.linkThreshold = 0.12,
    this.evolveThreshold = 0.7,
    this.neighborBonus = 0.5,
    this.maxNotes = 500,
    DateTime Function()? clock,
    Future<List<double>> Function(String text)? embed,
  })  : _clock = clock,
        _embed = embed;

  final double linkThreshold;
  final double evolveThreshold;
  final double neighborBonus;
  final int maxNotes;
  final DateTime Function()? _clock;

  /// Embedder semantik opsional (dari `memory.embed`). null → Jaccard
  /// literal saja (perilaku deterministik penuh).
  final Future<List<double>> Function(String text)? _embed;

  /// Cache vektor per id catatan (terisi saat add / loadJson).
  final Map<String, List<double>> _vectors = {};

  DateTime _now() => (_clock ?? () => DateTime.now().toUtc())();

  final Map<String, AmemNote> _notes = {};

  /// Counter monotonik statik per proses — menjamin id unik walau clock
  /// tersuntik tetap atau dua add jatuh di milidetik yang sama. Statik
  /// karena tool `_load` membuat instance baru tiap pemanggilan run(),
  /// sehingga counter per-instance bisa ter-reset di tengah graph yang sama.
  static int _seq = 0;

  int get length => _notes.length;
  List<AmemNote> get notes => _notes.values.toList();

  /// Stoplist kecil ID/EN (bukan pembahasan bahasa — hanya token fungsi).
  static const Set<String> _stopwords = {
    'yang', 'dan', 'di', 'ke', 'dari', 'untuk', 'pada', 'dengan', 'adalah',
    'itu', 'ini', 'atau', 'juga', 'akan', 'sudah', 'belum', 'tidak', 'bukan',
    'the', 'a', 'an', 'is', 'are', 'of', 'to', 'in', 'on', 'for', 'with',
    'and', 'or', 'at', 'by', 'be', 'was', 'were', 'it', 'this', 'that',
  };

  /// Tokenizer deterministik: huruf/angka, lowercase, buang stopword dan
  /// token 1 karakter.
  static Set<String> tokenize(String text) {
    final raw = RegExp(r'[a-z0-9]+')
        .allMatches(text.toLowerCase())
        .map((m) => m.group(0)!)
        .where((t) => t.length > 1 && !_stopwords.contains(t))
        .toSet();
    return raw;
  }

  /// Jaccard dua set token.
  static double jaccard(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final inter = a.intersection(b).length;
    final union = a.union(b).length;
    return inter / union;
  }

  /// Cosine dua vektor; vektor beda dimensi / kosong → 0 (fail-closed,
  /// tidak pernah error hanya karena model berganti).
  static double cosine(List<double>? a, List<double>? b) {
    if (a == null || b == null || a.isEmpty || b.isEmpty) return 0;
    if (a.length != b.length) return 0;
    var dot = 0.0, na = 0.0, nb = 0.0;
    for (var i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      na += a[i] * a[i];
      nb += b[i] * b[i];
    }
    if (na == 0 || nb == 0) return 0;
    return dot / (math.sqrt(na) * math.sqrt(nb));
  }

  /// Similarity gabungan: 0.5 × Jaccard + 0.5 × cosine (bila kedua vektor
  /// tersedia), selain itu Jaccard saja.
  double _pairSim(Set<String> kwA, List<double>? vA, Set<String> kwB,
      List<double>? vB) {
    final kw = jaccard(kwA, kwB);
    final sem = cosine(vA, vB);
    if (sem > 0) return 0.5 * kw + 0.5 * sem;
    return kw;
  }

  /// Tambah catatan baru atau evolve catatan lama. Kembalikan outcome:
  /// evolved bila similarity dengan catatan yang ada > [evolveThreshold];
  /// selain itu catatan baru + tautan ke semua catatan dengan similarity
  /// >= [linkThreshold].
  Future<AmemAddOutcome> add(
    String content, {
    String? id,
    List<String> tags = const [],
  }) async {
    final now = _now();
    final tokens = tokenize(content);
    if (tokens.isEmpty) {
      throw ArgumentError('konten tidak menghasilkan kata kunci apa pun');
    }
    final vector = await _vectorOf(content);

    // Cari kandidat evolusi: paling mirip (keyword + semantik bila ada).
    String? bestId;
    var bestScore = 0.0;
    for (final entry in _notes.entries) {
      final score = _pairSim(
        tokens, vector, entry.value.keywords, entry.value.vector,
      );
      if (score > bestScore) {
        bestScore = score;
        bestId = entry.key;
      }
    }
    if (bestId != null && bestScore > evolveThreshold) {
      final target = _notes[bestId]!;
      target.history = [
        ...target.history.take(AmemNote.maxHistoryEntries - 1),
        'evolved-from-new-note@$now: ${_clip(content, 80)}',
      ];
      target.keywords = {...target.keywords, ...tokens};
      target.tags = {...target.tags, ...tags};
      target.evolutionCount += 1;
      target.updatedAt = now;
      await _refreshLinks(bestId);
      return AmemAddOutcome(
        note: target,
        evolvedFromId: bestId,
        linkedIds: target.links.keys.toList(),
      );
    }

    final noteId = id ??
        'note-${now.millisecondsSinceEpoch.toRadixString(36)}-${_seq++}';
    if (_notes.containsKey(noteId)) {
      throw StateError('id catatan sudah ada: $noteId');
    }
    if (_notes.length >= maxNotes) {
      throw StateError('memori A-Mem penuh (maks $maxNotes catatan)');
    }
    final note = AmemNote(
      id: noteId,
      content: content,
      context: _clip(
        RegExp(r'^(.*?[.!?])')
                .firstMatch(content)
                ?.group(1)
                ?.trim() ??
            content,
        160,
      ),
      keywords: tokens,
      tags: {...tags},
      createdAt: now,
      updatedAt: now,
      vector: vector,
    );
    _notes[noteId] = note;
    if (vector != null) _vectors[noteId] = vector;
    final linked = await _refreshLinks(noteId);
    return AmemAddOutcome(
      note: note,
      evolvedFromId: null,
      linkedIds: linked,
    );
  }

  /// Embed konten via embedder opsional; null / gagal → tanpa vektor
  /// (fallback Jaccard, tidak pernah melempar ke pemanggil).
  Future<List<double>?> _vectorOf(String content) async {
    final embed = _embed;
    if (embed == null) return null;
    try {
      final v = await embed(content);
      return v.isEmpty ? null : v;
    } catch (_) {
      // best-effort: embedder gagal → fallback Jaccard literal.
      return null;
    }
  }

  /// Hitung ulang tautan dua arah untuk [noteId]; kembalikan id tetangga.
  Future<List<String>> _refreshLinks(String noteId) async {
    final note = _notes[noteId]!;
    final linked = <String>[];
    for (final other in _notes.values) {
      if (other.id == noteId) continue;
      final score = _pairSim(
        note.keywords, _vectors[noteId] ?? note.vector,
        other.keywords, _vectors[other.id] ?? other.vector,
      );
      if (score >= linkThreshold) {
        note.links[other.id] = score;
        other.links[noteId] = score;
        other.updatedAt = _now();
        linked.add(other.id);
      } else {
        note.links.remove(other.id);
        other.links.remove(noteId);
      }
    }
    return linked;
  }

  /// Retrieval: skor langsung + bonus tetangga satu hop. Tetangga
  /// disertakan agar operator bisa menelusuri graph. Dengan embedder,
  /// skor langsung = 0.5 × Jaccard + 0.5 × cosine(query, catatan).
  Future<List<AmemHit>> search(String query, {int topK = 5}) async {
    final q = tokenize(query);
    final qVec = await _vectorOf(query);
    final direct = <String, double>{
      for (final n in _notes.values)
        n.id: _pairSim(q, qVec, n.keywords, _vectors[n.id] ?? n.vector),
    };
    final hits = <AmemHit>[];
    for (final n in _notes.values) {
      final d = direct[n.id] ?? 0;
      var bestNeighbor = 0.0;
      for (final neighborId in n.links.keys) {
        final nd = direct[neighborId] ?? 0;
        if (nd > bestNeighbor) bestNeighbor = nd;
      }
      final via = neighborBonus * bestNeighbor;
      final total = d + via;
      if (total <= 0) continue;
      hits.add(AmemHit(note: n, score: total, direct: d, viaLink: via));
    }
    hits.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return a.note.id.compareTo(b.note.id);
    });
    return hits.take(topK).toList();
  }

  /// Tetangga langsung satu catatan (untuk penelusuran graph).
  List<({AmemNote note, double score})> related(String id) {
    final note = _notes[id];
    if (note == null) return const [];
    final out = <({AmemNote note, double score})>[];
    for (final entry in note.links.entries) {
      final neighbor = _notes[entry.key];
      if (neighbor != null) {
        out.add((note: neighbor, score: entry.value));
      }
    }
    out.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return a.note.id.compareTo(b.note.id);
    });
    return out;
  }

  bool remove(String id) {
    final note = _notes.remove(id);
    if (note == null) return false;
    _vectors.remove(id);
    for (final other in _notes.values) {
      other.links.remove(id);
    }
    return true;
  }

  AmemNote? byId(String id) => _notes[id];

  Map<String, dynamic> toJson() => {
        'notes': _notes.values.map((n) => n.toJson()).toList(),
      };

  void loadJson(Map<String, dynamic> json) {
    _notes.clear();
    final list = json['notes'];
    if (list is! List) return;
    _vectors.clear();
    for (final e in list) {
      if (e is! Map<String, dynamic>) continue;
      final note = AmemNote.fromJson(e);
      _notes[note.id] = note;
      final v = note.vector;
      if (v != null && v.isNotEmpty) _vectors[note.id] = v;
    }
  }

  static String _clip(String s, int max) {
    s = s.trim();
    if (s.length <= max) return s;
    return '${s.substring(0, max)}…';
  }
}
