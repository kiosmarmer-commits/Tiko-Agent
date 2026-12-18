import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

int _tmpSeq = 0;

/// Nexus memory plugin (plugin Hermes-parity): graph memory lokal.
///
/// Fakta disimpan sebagai triple `subjek -> relasi -> objek` yang diparsing
/// dari teks rekaman. Pencarian bekerja BFS dari entitas (node) yang
/// disebut di query, lalu mengembalikan fakta sepanjang path yang dilalui —
/// jadi pertanyaan seperti "siapa yang bekerja dengan Alice" bisa terjawab
/// lewat rantai fakta, bukan sekadar kecocokan substring.
///
/// Lokal dan offline-first: state disimpan JSON (node + adjacency) di
/// [path] secara atomik.
class NexusMemoryProvider implements MemoryProvider {
  NexusMemoryProvider({required this.path, this.maxDepth = 3}) {
    _load();
  }

  final String path;
  final int maxDepth;

  /// Node: nama entitas (lowercase) -> id rekaman asal.
  final Map<String, String> _nodes = {};

  /// Adjacency: subjek -> (relasi, objek).
  final Map<String, List<_NexusEdge>> _edges = {};

  /// Fakta lengkap: id -> triple.
  final Map<String, _NexusFact> _facts = {};

  @override
  String get name => 'nexus';

  static final _tripleRe = RegExp(
    r'^(?<s>[^->]+?)\s*->\s*(?<r>[^->]+?)\s*->\s*(?<o>[^->]+?)$',
  );
  static final _tokenRe = RegExp(r'[\p{L}\p{N}]+', unicode: true);

  /// Memecah teks menjadi triple bila memenuhi format
  /// `subjek -> relasi -> objek`; null bila bukan fakta graph.
  static ({String subject, String relation, String object})? parseTriple(
    String text,
  ) {
    final m = _tripleRe.firstMatch(text.trim());
    if (m == null) return null;
    final s = m.namedGroup('s')!.trim();
    final r = m.namedGroup('r')!.trim();
    final o = m.namedGroup('o')!.trim();
    if (s.isEmpty || r.isEmpty || o.isEmpty) return null;
    return (subject: s, relation: r, object: o);
  }

  void _indexFact(_NexusFact fact) {
    _facts[fact.id] = fact;
    _nodes.putIfAbsent(fact.subject.toLowerCase(), () => fact.id);
    _nodes.putIfAbsent(fact.object.toLowerCase(), () => fact.id);
    _edges
        .putIfAbsent(fact.subject.toLowerCase(), () => [])
        .add(
          _NexusEdge(
            relation: fact.relation,
            object: fact.object.toLowerCase(),
          ),
        );
    _edges
        .putIfAbsent(fact.object.toLowerCase(), () => [])
        .add(
          _NexusEdge(
            relation: 'inverse of ${fact.relation}',
            object: fact.subject.toLowerCase(),
          ),
        );
  }

  @override
  Future<void> upsert(MemoryRecord record) async {
    final triple = parseTriple(record.text);
    if (triple == null) return;
    _indexFact(
      _NexusFact(
        id: record.id,
        subject: triple.subject,
        relation: triple.relation,
        object: triple.object,
        ownerKey: record.ownerKey,
        tags: record.tags,
        createdAt: record.createdAt ?? DateTime.now().toUtc(),
      ),
    );
    await _save();
  }

  /// Entitas di query yang cocok dengan node graph.
  Iterable<String> _mentionedEntities(String query, String? ownerKey) sync* {
    final tokens = _tokenRe
        .allMatches(query.toLowerCase())
        .map((m) => m.group(0)!)
        .toSet();
    for (final node in _nodes.keys) {
      if (ownerKey != null) {
        final fact = _facts[_nodes[node]];
        if (fact == null || fact.ownerKey != ownerKey) continue;
      }
      if (tokens.contains(node) || query.toLowerCase().contains(node)) {
        yield node;
      }
    }
  }

  /// BFS multi-sumber dari entitas yang disebut di query; mengembalikan
  /// fakta unik sepanjang path yang dilalui (maks [maxDepth] hop).
  List<_NexusFact> _bfs(List<String> starts, String? ownerKey) {
    final visitedNodes = <String>{...starts};
    final seenFacts = <String>{};
    final out = <_NexusFact>[];
    var frontier = starts;
    for (var depth = 0; depth < maxDepth && frontier.isNotEmpty; depth++) {
      final next = <String>[];
      for (final node in frontier) {
        for (final edge in _edges[node] ?? const <_NexusEdge>[]) {
          for (final fact in _facts.values) {
            if (ownerKey != null && fact.ownerKey != ownerKey) continue;
            final matches =
                (fact.subject.toLowerCase() == node &&
                    fact.object.toLowerCase() == edge.object) ||
                (fact.object.toLowerCase() == node &&
                    fact.subject.toLowerCase() == edge.object);
            if (!matches) continue;
            if (seenFacts.add(fact.id)) out.add(fact);
          }
          if (visitedNodes.add(edge.object)) next.add(edge.object);
        }
      }
      frontier = next;
    }
    return out;
  }

  @override
  Future<List<MemoryRecord>> search(
    String query, {
    int k = 8,
    String? ownerKey,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final starts = _mentionedEntities(q, ownerKey).toList();
    if (starts.isEmpty) return const [];
    final facts = _bfs(starts, ownerKey);
    return facts.take(k).map((f) {
      final hopDepth = _depthOf(starts, f);
      return MemoryRecord(
        id: f.id,
        text: '${f.subject} -> ${f.relation} -> ${f.object}',
        score: (1.0 / (1 + hopDepth)).clamp(0.0, 1.0),
        ownerKey: f.ownerKey,
        tags: f.tags,
        createdAt: f.createdAt,
      );
    }).toList();
  }

  int _depthOf(List<String> starts, _NexusFact f) {
    final subject = f.subject.toLowerCase();
    final object = f.object.toLowerCase();
    for (final s in starts) {
      if (s == subject || s == object) return 0;
    }
    return 1;
  }

  @override
  Future<void> forget(String id) async {
    if (_facts.remove(id) == null) return;
    _bangunUlangIndeks();
    await _save();
  }

  /// Bangun ulang [_nodes] dan [_edges] dari fakta yang tersisa, agar
  /// menghapus satu fakta tidak ikut menghapus edge/node milik fakta lain
  /// yang masih memakai entitas yang sama.
  void _bangunUlangIndeks() {
    _nodes.clear();
    _edges.clear();
    final semua = List<_NexusFact>.of(_facts.values);
    for (final fact in semua) {
      _indexFact(fact);
    }
  }

  void _load() {
    final f = File(path);
    if (!f.existsSync()) return;
    try {
      final json = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      final facts = json['facts'] as Map<String, dynamic>? ?? {};
      facts.forEach((id, raw) {
        final m = raw as Map<String, dynamic>;
        _indexFact(
          _NexusFact(
            id: id,
            subject: m['subject'] as String? ?? '',
            relation: m['relation'] as String? ?? '',
            object: m['object'] as String? ?? '',
            ownerKey: m['owner_key'] as String?,
            tags:
                (m['tags'] as List<dynamic>?)?.map((e) => '$e').toList() ??
                const [],
            createdAt:
                DateTime.tryParse(m['created_at'] as String? ?? '') ??
                DateTime.now().toUtc(),
          ),
        );
      });
    } catch (_) {
      // Graph korup dimulai kosong; upsert berikutnya membangun ulang.
      // best-effort
    }
  }

  Future<void> _save() async {
    await File(path).parent.create(recursive: true);
    final tmp = File(
      '$path.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp',
    );
    await tmp.writeAsString(
      jsonEncode({
        'facts': {
          for (final e in _facts.entries)
            e.key: {
              'subject': e.value.subject,
              'relation': e.value.relation,
              'object': e.value.object,
              'owner_key': e.value.ownerKey,
              'tags': e.value.tags,
              'created_at': e.value.createdAt.toIso8601String(),
            },
        },
        'nodes': _nodes,
      }),
    );
    await tmp.rename(path);
  }
}

class _NexusEdge {
  _NexusEdge({required this.relation, required this.object});

  final String relation;
  final String object;
}

class _NexusFact {
  _NexusFact({
    required this.id,
    required this.subject,
    required this.relation,
    required this.object,
    this.ownerKey,
    this.tags = const [],
    required this.createdAt,
  });

  final String id;
  final String subject;
  final String relation;
  final String object;
  final String? ownerKey;
  final List<String> tags;
  final DateTime createdAt;
}
