import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

import 'langextract.dart';

int _tmpSeq = 0;

/// F29 — memori graf entitas ala HippoRAG (arXiv 2405.14831) untuk
/// retrieval **multi-hop** di atas fakta teks biasa.
///
/// HippoRAG meniru jalur memori hippocampus: fakta di-*open information
/// extraction* menjadi simpul entitas + relasi, lalu query memicu
/// **Personalized PageRank (PPR)** di atas graf — sehingga pertanyaan yang
/// tidak berbagi kata dengan fakta target tetap dapat dijawab bila tersambung
/// lewat entitas perantara (mis. "di mana Alice bekerja kota apa?" →
/// Alice → Acme → Paris), yang tidak mungkin dicapai FTS/vektor murni.
///
/// Ekstraksi entitas di sini **deterministik tanpa LLM** (konvensi repo):
/// rangkaian token berkapital + nama berkutip; relasi = ko-okurensi dalam
/// satu fakta (bobot = jumlah fakta bersama). Kontrak fail-closed:
/// - Query tanpa entitas cocok → hasil kosong (tidak pernah menebak).
/// - Persist atomik best-effort; file korup → mulai kosong, tidak melempar.
/// - Fakta yang tidak aktif (bi-temporal F25) disaring pemanggil — indeks
///   menerima peta fakta yang layak saja.
class EntityGraphHit {
  const EntityGraphHit({
    required this.factId,
    required this.score,
    required this.matchedEntities,
    required this.hops,
  });

  final String factId;

  /// Skor PPR agregat — makin tinggi makin relevan.
  final double score;

  /// Entitas seed yang cocok dengan query.
  final List<String> matchedEntities;

  /// Hop graf minimum dari seed ke entitas fakta ini (0 = fakta seed sendiri).
  final int hops;

  Map<String, dynamic> toJson() => {
    'fact_id': factId,
    'score': score,
    'matched_entities': matchedEntities,
    'hops': hops,
  };
}

class EntityGraphMemory {
  EntityGraphMemory({
    required this.path,
    this.damping = 0.85,
    this.iterations = 20,
    this.maxEntities = 2000,
  });

  final String path;
  final double damping;
  final int iterations;

  /// Cap anti-tumbuh-tanpa-batas; eviksi deterministik entitas terkecil
  /// (lexicographic) — relasi diturunkan ulang dari peta fakta saat query,
  /// sehingga tidak perlu cap tersendiri.
  final int maxEntities;

  /// entity (nama kanonik, kapital apa adanya) -> id fakta yang memuatnya.
  final Map<String, Set<String>> _entityFacts = {};
  final Map<String, Set<String>> _factEntities = {};

  bool _loaded = false;
  bool _dirty = false;

  int get entityCount => _entityFacts.length;

  /// Muat graf dari disk (sekali). Korup/format salah → kosong, tak melempar.
  void load() {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = File(path);
      if (!f.existsSync()) return;
      final json = jsonDecode(f.readAsStringSync());
      if (json is! Map<String, dynamic>) return;
      final ents = json['entities'];
      if (ents is Map<String, dynamic>) {
        for (final e in ents.entries) {
          final ids = (e.value as List? ?? const [])
              .whereType<String>()
              .toSet();
          if (e.key.isNotEmpty && ids.isNotEmpty) {
            _entityFacts[e.key] = ids;
          }
        }
        _rebuildFactEntities();
      }
    } catch (_) {
      _entityFacts.clear();
      _factEntities.clear();
    }
  }

  /// Rekonstruksi peta fakta → entitas dari peta entitas → fakta
  /// (persist hanya menyimpan satu arah agar file minimum).
  void _rebuildFactEntities() {
    _factEntities.clear();
    for (final e in _entityFacts.entries) {
      for (final fid in e.value) {
        _factEntities.putIfAbsent(fid, () => <String>{}).add(e.key);
      }
    }
  }

  /// Persist atomik (tmp + rename), best-effort — gagal disk tidak melempar.
  void save() {
    try {
      final f = File(path);
      if (!f.parent.existsSync()) f.parent.createSync(recursive: true);
      final tmp = File(
        '${f.path}.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp',
      );
      tmp.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'schema': 'tiko-entity-graph/1',
          'entities': {
            for (final e in _entityFacts.entries)
              e.key: e.value.toList()..sort(),
          },
        }),
      );
      tmp.renameSync(f.path);
      _dirty = false;
    } catch (_) {
      // Graf dapat dibangun ulang dari fakta; kegagalan persist diabaikan.
    }
  }

  /// Tokenisasi deterministik: huruf/angka sebagai token.
  static List<String> _tokens(String text) {
    final out = <String>[];
    final buf = StringBuffer();
    for (final code in text.runes) {
      final ch = String.fromCharCode(code);
      final isWord = RegExp(r'[A-Za-z0-9]').hasMatch(ch);
      if (isWord) {
        buf.write(ch);
      } else if (buf.isNotEmpty) {
        out.add(buf.toString());
        buf.clear();
      }
    }
    if (buf.isNotEmpty) out.add(buf.toString());
    return out;
  }

  /// Ekstraksi entitas deterministik: rangkaian token berkapital (kapital
  /// di huruf pertama, panjang >= 2) + nama berkutip; bukan stopword.
  static const Set<String> _stopwords = {
    'The',
    'This',
    'That',
    'These',
    'Those',
    'There',
    'Then',
    'When',
    'What',
    'Who',
    'Where',
    'Why',
    'How',
    'And',
    'But',
    'For',
    'Not',
    'Dia',
    'Ia',
    'Kita',
    'Kami',
    'Mereka',
    'Ini',
    'Itu',
    'Dan',
    'Tapi',
    'Karena',
    'Jika',
    'Bila',
    'Saat',
    'Ketika',
    'Ada',
  };

  static List<String> extractEntities(String text) {
    final tokens = _tokens(text);
    final out = <String>[];
    var i = 0;
    while (i < tokens.length) {
      if (!_isCapitalized(tokens[i])) {
        i++;
        continue;
      }
      final run = <String>[tokens[i]];
      var j = i + 1;
      while (j < tokens.length && _isCapitalized(tokens[j])) {
        run.add(tokens[j]);
        j++;
      }
      final candidate = run.join(' ');
      final isStop = run.every((w) => _stopwords.contains(w));
      if (!isStop && candidate.length >= 2) {
        out.add(candidate);
      }
      i = j;
    }
    return out;
  }

  static bool _isCapitalized(String t) =>
      t.length >= 2 &&
      RegExp(r'^[A-Z]').hasMatch(t) &&
      RegExp(r'^[A-Za-z0-9]+$').hasMatch(t);

  /// Indeks satu fakta: entitasnya terdaftar dan saling terhubung
  /// (ko-okurensi). Idempoten per fakta — indeks ulang fakta sama tidak
  /// menduplikasi. Return daftar entitas yang terdeteksi.
  List<String> indexFact(Fact fact) {
    load();
    final existing = _factEntities[fact.id];
    if (existing != null) {
      return existing.toList()..sort();
    }
    final entities = extractEntities(fact.text);
    if (entities.length < 2) {
      return entities;
    }
    final unique = entities.toSet();
    _factEntities[fact.id] = unique;
    for (final e in unique) {
      _entityFacts.putIfAbsent(e, () => <String>{}).add(fact.id);
    }
    _enforceCaps();
    _dirty = true;
    return unique.toList()..sort();
  }

  void _enforceCaps() {
    while (_entityFacts.length > maxEntities) {
      final oldest = _entityFacts.keys.reduce(
        (a, b) => a.compareTo(b) <= 0 ? a : b,
      );
      _dropEntity(oldest);
    }
  }

  void _dropEntity(String entity) {
    final factIds = _entityFacts.remove(entity);
    if (factIds == null) return;
    for (final fid in factIds) {
      _factEntities[fid]?.remove(entity);
      if (_factEntities[fid] != null && _factEntities[fid]!.isEmpty) {
        _factEntities.remove(fid);
      }
    }
  }

  /// Bangun peta adjacency berbobot dari indeks: bobot = jumlah fakta
  /// bersama (ko-okurensi). Deterministik (urutan sorted).
  Map<String, Map<String, double>> _adjacency() {
    final adj = <String, Map<String, double>>{};
    final entities = _entityFacts.keys.toList()..sort();
    for (var i = 0; i < entities.length; i++) {
      for (var j = i + 1; j < entities.length; j++) {
        final shared = _entityFacts[entities[i]]!.intersection(
          _entityFacts[entities[j]]!,
        );
        if (shared.isEmpty) continue;
        adj.putIfAbsent(entities[i], () => {})[entities[j]] = shared.length
            .toDouble();
        adj.putIfAbsent(entities[j], () => {})[entities[i]] = shared.length
            .toDouble();
      }
    }
    return adj;
  }

  /// Seed entitas dari query: cocok persis (case-insensitive) bila nama
  /// entitas muncul sebagai rangkaian kata di query.
  List<String> _seeds(String query) {
    final qTokens = _tokens(query).map((t) => t.toLowerCase()).toList();
    final seeds = <String>[];
    for (final entity in _entityFacts.keys) {
      final eTokens = _tokens(entity).map((t) => t.toLowerCase()).toList();
      final n = eTokens.length;
      for (var i = 0; i + n <= qTokens.length; i++) {
        var match = true;
        for (var k = 0; k < n; k++) {
          if (qTokens[i + k] != eTokens[k]) {
            match = false;
            break;
          }
        }
        if (match) {
          seeds.add(entity);
          break;
        }
      }
    }
    return seeds..sort();
  }

  /// Personalized PageRank dari seed — inti multi-hop HippoRAG.
  /// next(node) = (1-damping) * seedMass (bila seed) + damping * propagasi.
  Map<String, double> _pageRank(
    Map<String, Map<String, double>> adj,
    List<String> seeds,
  ) {
    var rank = <String, double>{for (final node in adj.keys) node: 0.0};
    if (seeds.isEmpty) return rank;
    final seedMass = 1.0 / seeds.length;
    for (var iter = 0; iter < iterations; iter++) {
      final next = <String, double>{
        for (final node in rank.keys)
          node: seeds.contains(node) ? (1 - damping) * seedMass : 0.0,
      };
      for (final node in adj.keys) {
        final mass = rank[node] ?? 0;
        if (mass <= 0) continue;
        final neighbors = adj[node]!;
        final total = neighbors.values.fold(0.0, (a, b) => a + b);
        if (total == 0) continue;
        for (final e in neighbors.entries) {
          next[e.key] = (next[e.key] ?? 0) + damping * mass * (e.value / total);
        }
      }
      rank = next;
    }
    return rank;
  }

  /// Jarak hop minimum (BFS) dari seed set ke setiap entitas.
  Map<String, int> _hops(
    Map<String, Map<String, double>> adj,
    List<String> seeds,
  ) {
    final dist = <String, int>{for (final s in seeds) s: 0};
    final queue = <String>[...seeds];
    var head = 0;
    while (head < queue.length) {
      final node = queue[head++];
      for (final nb in (adj[node] ?? const {}).keys) {
        if (!dist.containsKey(nb)) {
          dist[nb] = dist[node]! + 1;
          queue.add(nb);
        }
      }
    }
    return dist;
  }

  /// Retrieval multi-hop: seed dari query → PPR → fakta diranking agregat
  /// massa PPR entitasnya. Fakta yang tidak ada di [facts] (mis. sudah
  /// tidak aktif / di luar scope) dilewati. Kosong bila query tidak
  /// menyentuh entitas mana pun (fail-closed).
  List<EntityGraphHit> search(
    String query, {
    required Map<String, Fact> facts,
    int topK = 5,
  }) {
    load();
    final seeds = _seeds(query);
    if (seeds.isEmpty) return const [];
    final adj = _adjacency();
    final rank = _pageRank(adj, seeds);
    final hopMap = _hops(adj, seeds);

    final scored = <EntityGraphHit>[];
    for (final e in _factEntities.entries) {
      final fact = facts[e.key];
      if (fact == null) continue;
      var score = 0.0;
      var minHop = 1 << 30;
      for (final entity in e.value) {
        score += rank[entity] ?? 0;
        final h = hopMap[entity];
        if (h != null && h < minHop) minHop = h;
      }
      if (score <= 0) continue;
      scored.add(
        EntityGraphHit(
          factId: e.key,
          score: score,
          matchedEntities: seeds.where(e.value.contains).toList()..sort(),
          hops: minHop == 1 << 30 ? 0 : minHop,
        ),
      );
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return a.factId.compareTo(b.factId);
    });
    return scored.take(topK.clamp(1, 50)).toList();
  }

  /// Indeks semua fakta aktif sekaligus (pintasan build ulang).
  int indexFacts(Iterable<Fact> facts) {
    var n = 0;
    for (final f in facts) {
      final entities = indexFact(f);
      if (entities.length >= 2) n++;
    }
    if (_dirty) save();
    return n;
  }

  /// Buang fakta dari indeks (mis. setelah invalidate/hapus).
  void removeFact(String factId) {
    load();
    final entities = _factEntities.remove(factId);
    if (entities == null) return;
    for (final e in entities) {
      _entityFacts[e]?.remove(factId);
      if (_entityFacts[e] != null && _entityFacts[e]!.isEmpty) {
        _entityFacts.remove(e);
      }
    }
    _dirty = true;
    save();
  }

  /// Ingest teks bebas ala langextract (docs/103): teks dipecah per
  /// kalimat ter-grounding ([extractGroundedEntities]), kalimat dengan
  /// **>= 2 entitas** diindeks sebagai fakta id `<source>#<sentenceId>`
  /// (relasi ko-okurensi butuh dua simpul). Return jumlah fakta
  /// terindeks. Idempoten per source (fakta sama id-nya sama).
  int ingestText(String text, {String source = 'text'}) {
    var n = 0;
    for (final s in groundedSentences(text)) {
      final entities = extractGroundedEntities(s.text);
      if (entities.length < 2) continue;
      final fact = Fact(id: '${source}#${s.id}', text: s.text, kind: 'fact');
      if (indexFact(fact).length >= 2) n++;
    }
    if (_dirty) save();
    return n;
  }
}
