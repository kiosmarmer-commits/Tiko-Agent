import 'dart:math' as math;

import 'package:agent_core/agent_core.dart';
import 'package:uuid/uuid.dart';

import 'memory_validation.dart';

/// In-memory MemoryStore with simple token FTS + optional embeddings (M2 foundation).
///
/// Production path will swap to drift + SQLite FTS5 (see schema.sql).
class InMemoryStore
    implements
        MemoryStore,
        OwnerScopedMemoryStore,
        MemoryFactDeleter,
        MemoryFactReview,
        MemoryFactEditor {
  InMemoryStore({
    this.vectorIndex,
    this.embedder,
    this.recencyHalfLifeDays,
    this.linkFacts = false,
  });

  final VectorIndex? vectorIndex;
  final Future<List<double>> Function(String text)? embedder;

  /// R11 (docs/22) — recency half-life opsional (hari): bila di-set, skor
  /// BM25F dikali peluruhan eksponensial 0.5^(umurHari/halfLife) berdasarkan
  /// createdAt. Null (default) mematikan peluruhan — perilaku lama tetap.
  /// Referensi: time-decay retrieval (Campos et al. 2014, IR survey).
  final double? recencyHalfLifeDays;

  /// R3 (docs/22, HippoRAG; Gutiérrez et al. 2024) — ekspansi satu
  /// lompatan antar-fakta via entity link (opt-in, default false): token
  /// langka (df ≤ 3, panjang ≥ 4) dianggap entitas; fakta yang berbagi
  /// entitas dengan 3 hit teratas ditambahkan dengan skor turunan 0.3×.
  final bool linkFacts;

  final List<Message> messages = [];
  final Map<String, Fact> facts = {};
  final _uuid = const Uuid();

  /// Optional post-turn hook used by AgentLoop.
  Future<void> Function(Session session)? afterTurnHook;

  @override
  Future<void> addMessage(Message m) async {
    messages.add(m);
  }

  @override
  Future<void> upsertFact(Fact f) async {
    validateMemoryFactText(f.text);
    // Dedup by high textual overlap (simple).
    for (final existing in facts.values) {
      if (existing.ownerKey == f.ownerKey &&
          _jaccard(existing.text, f.text) > 0.85) {
        // Fase 52 — S5 (docs/33 §4): konflik dua fakta diselesaikan
        // deterministik — provenance lebih tinggi menang; seri → terbaru.
        // Provenance tersimpan tetap hasil _mergeProvenance (konservatif,
        // fakta dedup tidak pernah naik trust hanya karena sumber baru).
        final conflict = ProvenanceTrust.resolveConflict(existing, f);
        facts[existing.id] = Fact(
          id: existing.id,
          text: conflict.winner.text,
          kind: f.kind,
          importance: f.importance > existing.importance
              ? f.importance
              : existing.importance,
          sourceSession: f.sourceSession ?? existing.sourceSession,
          ownerKey: f.ownerKey ?? existing.ownerKey,
          createdAt:
              existing.createdAt ?? f.createdAt ?? DateTime.now().toUtc(),
          provenance: _mergeProvenance(existing.provenance, f.provenance),
          confidence: f.confidence < existing.confidence
              ? f.confidence
              : existing.confidence,
          ttlDays: f.ttlDays ?? existing.ttlDays,
          state: existing.state == 'active' && f.state == 'active'
              ? 'active'
              : 'pending',
  validFrom: f.validFrom ?? existing.validFrom,
  validUntil: f.validUntil ?? existing.validUntil,
);
        final winnerText = conflict.winner.text;
        if (vectorIndex != null && embedder != null && winnerText.isNotEmpty) {
          final v = await embedder!(winnerText);
          if (v.isNotEmpty) {
            await vectorIndex!.upsert(existing.id, v, {
              'text': winnerText,
              'owner_key': facts[existing.id]?.ownerKey,
            });
          }
        }
        return;
      }
    }
    final id = f.id.isEmpty ? _uuid.v4() : f.id;
    final fact = Fact(
      id: id,
      text: f.text,
      kind: f.kind,
      importance: f.importance,
      sourceSession: f.sourceSession,
      ownerKey: f.ownerKey,
      createdAt: f.createdAt ?? DateTime.now().toUtc(),
      provenance: f.provenance,
      confidence: f.confidence,
      ttlDays: f.ttlDays,
      state: f.state,
  validFrom: f.validFrom,
  validUntil: f.validUntil,
);
    facts[id] = fact;
    if (vectorIndex != null && embedder != null) {
      final v = await embedder!(fact.text);
      if (v.isNotEmpty) {
        await vectorIndex!.upsert(id, v, {
          'text': fact.text,
          'owner_key': fact.ownerKey,
        });
      }
    }
  }

  @override
  Future<List<MemoryHit>> search(String query, {int k = 8}) async =>
      _search(query, k: k);

  @override
  Future<List<MemoryHit>> searchForOwner(
    String query, {
    required String ownerKey,
    int k = 8,
  }) async {
    if (ownerKey.trim().isEmpty) return const [];
    return _search(query, k: k, ownerKey: ownerKey);
  }

  Future<List<MemoryHit>> _search(
    String query, {
    required int k,
    String? ownerKey,
  }) async {
    final now = DateTime.now().toUtc();
    final qTokens = _tokens(query);
    final textHits = _bm25fSearch(qTokens, ownerKey: ownerKey, now: now);
    textHits.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return a.id.compareTo(b.id);
    });

    // R3 — HippoRAG-lite: ekspansi satu lompatan dari entitas hit teratas
    // (opt-in) sebelum fusi hybrid, sehingga fakta terkait ikut kandidat.
    if (linkFacts && textHits.isNotEmpty) {
      textHits.addAll(
        _expandLinkedFacts(textHits, k: k, ownerKey: ownerKey, now: now),
      );
      textHits.sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) return byScore;
        return a.id.compareTo(b.id);
      });
    }

    // Hybrid: merge with vector if available (simple RRF).
    if (vectorIndex != null && embedder != null && query.trim().isNotEmpty) {
      final emb = await embedder!(query);
      if (emb.isNotEmpty) {
        final vHits = await vectorIndex!.topK(emb, k);
        final scopedVectorHits = vHits.where((v) {
          final fact = facts[v.id];
          return fact != null &&
              (ownerKey == null || fact.ownerKey == ownerKey) &&
              !fact.isExpiredAt(now);
        }).toList();
        return _rrf([
          textHits.take(20).toList(),
          scopedVectorHits
              .map(
                (v) => MemoryHit(
                  id: v.id,
                  text:
                      (v.meta['text'] as String?) ?? facts[v.id]?.text ?? v.id,
                  score: v.score,
                  provenance: facts[v.id]?.provenance ?? Provenance.unknown,
                  confidence: facts[v.id]?.confidence ?? 0.5,
                  state: facts[v.id]?.state ?? 'pending',
                  ttlDays: facts[v.id]?.ttlDays,
                  ownerKey: facts[v.id]?.ownerKey,
                  createdAt: facts[v.id]?.createdAt,
                ),
              )
              .toList(),
        ], top: k);
      }
    }

    return textHits.take(k).toList();
  }

  @override
  Future<void> afterTurn(Session session) async {
    await afterTurnHook?.call(session);
  }

  Future<List<Fact>> listFacts() async => facts.values.toList();

  @override
  Future<Fact?> factById(String id) async => facts[id];

  @override
  Future<bool> reviewFact(
    String id, {
    required String state,
    Provenance? provenance,
  }) async {
    final existing = facts[id];
    if (existing == null) return false;
    facts[id] = factWithReview(
      existing,
      state: state,
      provenance: provenance,
    );
    return true;
  }

  @override
  Future<bool> editFact(
    String id, {
    required String text,
    String? ownerKey,
    String? kind,
    double? importance,
  }) async {
    final existing = facts[id];
    if (existing == null) return false;
    validateMemoryFactText(text);
    final currentOwner = existing.ownerKey?.trim();
    final requestedOwner = ownerKey?.trim();
    if (currentOwner == null || currentOwner.isEmpty) {
      if (requestedOwner == null || requestedOwner.isEmpty) return false;
    } else if (requestedOwner != null && requestedOwner != currentOwner) {
      return false;
    }
    final updated = Fact(
      id: existing.id,
      text: text,
      kind: kind ?? existing.kind,
      importance: importance ?? existing.importance,
      sourceSession: existing.sourceSession,
      ownerKey: currentOwner == null || currentOwner.isEmpty
          ? requestedOwner
          : currentOwner,
      createdAt: existing.createdAt,
      provenance: Provenance.agent,
      confidence: existing.confidence.clamp(0.0, 0.3).toDouble(),
      ttlDays: existing.ttlDays,
      state: 'pending',
      validFrom: existing.validFrom,
      validUntil: existing.validUntil,
    );
    facts[id] = updated;
    final index = vectorIndex;
    if (index is VectorIndexRemover) {
      await (index as VectorIndexRemover).remove(id);
    }
    if (index != null && embedder != null) {
      final vector = await embedder!(updated.text);
      if (vector.isNotEmpty) {
        await index.upsert(id, vector, {
          'text': updated.text,
          'owner_key': updated.ownerKey,
        });
      }
    }
    return true;
  }

  @override
  Future<void> deleteFact(String id) async {
    facts.remove(id);
    final index = vectorIndex;
    if (index is VectorIndexRemover) {
      await (index as VectorIndexRemover).remove(id);
    }
  }

  List<MemoryHit> _rrf(
    List<List<MemoryHit>> rankings, {
    int k = 60,
    int top = 8,
  }) {
    final score = <String, double>{};
    final byId = <String, MemoryHit>{};
    for (final r in rankings) {
      for (var i = 0; i < r.length; i++) {
        final id = r[i].id;
        byId[id] = r[i];
        score.update(
          id,
          (s) => s + 1 / (k + i + 1),
          ifAbsent: () => 1 / (k + i + 1),
        );
      }
    }
    final ids = score.keys.toList()
      ..sort((a, b) => score[b]!.compareTo(score[a]!));
    return ids
        .take(top)
        .map(
          (id) => MemoryHit(
            id: id,
            text: byId[id]!.text,
            score: score[id]!,
            provenance: byId[id]!.provenance,
            confidence: byId[id]!.confidence,
            state: byId[id]!.state,
            ttlDays: byId[id]!.ttlDays,
            ownerKey: byId[id]!.ownerKey,
            createdAt: byId[id]!.createdAt,
          ),
        )
        .toList();
  }

  MemoryHit _hit(Fact fact, double score) => MemoryHit(
    id: fact.id,
    text: fact.text,
    score: score,
    provenance: fact.provenance,
    confidence: fact.confidence,
    state: fact.state,
    ttlDays: fact.ttlDays,
    ownerKey: fact.ownerKey,
    createdAt: fact.createdAt,
  );

  Provenance _mergeProvenance(Provenance a, Provenance b) {
    // A deduplicated fact must never become more trusted merely because a
    // later source is trusted. Preserve the less-trusted origin.
    if (a == Provenance.unknown &&
        (b == Provenance.user || b == Provenance.trustedConfig)) {
      return b;
    }
    if (a == Provenance.unknown || b == Provenance.unknown) {
      return Provenance.unknown;
    }
    if (a == Provenance.web || b == Provenance.web) return Provenance.web;
    if (a == Provenance.email || b == Provenance.email) return Provenance.email;
    if (a == Provenance.mcp || b == Provenance.mcp) return Provenance.mcp;
    if (a == Provenance.localFile || b == Provenance.localFile) {
      return Provenance.localFile;
    }
    if (a == Provenance.agent || b == Provenance.agent) return Provenance.agent;
    if (a == Provenance.memory || b == Provenance.memory) {
      return Provenance.memory;
    }
    return a;
  }

  List<String> _tokenList(String s) => unicodeTokenList(
        s,
        cjkBigrams: true,
        minLength: 2,
        preserveUnderscore: true,
      );

  Set<String> _tokens(String s) => unicodeTokenSet(
        s,
        cjkBigrams: true,
        minLength: 2,
        preserveUnderscore: true,
      );

  /// R3 — satu lompatan: entitas = token langka korpus (df ≤ 3, len ≥ 4);
  /// fakta terhubung yang belum jadi hit diberi skor 0.3 × (entitas
  /// bersama / jumlah entitas hit asal), maks k tambahan.
  List<MemoryHit> _expandLinkedFacts(
    List<MemoryHit> base, {
    required int k,
    required String? ownerKey,
    required DateTime now,
  }) {
    final df = <String, int>{};
    for (final f in facts.values) {
      for (final t in _tokens(f.text)) {
        df[t] = (df[t] ?? 0) + 1;
      }
    }
    bool isEntity(String t) => t.length >= 4 && (df[t] ?? 0) > 0 && df[t]! <= 3;
    final seen = base.map((h) => h.id).toSet();
    final added = <MemoryHit>[];
    for (final hit in base.take(3)) {
      final ents = _tokens(hit.text).where(isEntity).toSet();
      if (ents.isEmpty) continue;
      for (final f in facts.values) {
        if (seen.contains(f.id)) continue;
        if ((ownerKey != null && f.ownerKey != ownerKey) ||
            f.isExpiredAt(now)) {
          continue;
        }
        final shared = ents.intersection(_tokens(f.text)).length;
        if (shared == 0) continue;
        added.add(_hit(f, hit.score * 0.3 * shared / ents.length));
        seen.add(f.id);
        if (added.length >= k) return added;
      }
    }
    return added;
  }

  /// BM25F lexical ranking (Robertson et al. 2004; Zaragoza et al. 2004):
  /// dua field berbobot — teks fakta (w=1.0) dan kind fact/preference/episode
  /// (w=0.6) — dengan IDF Lucene selalu-positif, saturasi TF k1, dan
  /// normalisasi panjang dokumen berbobot b. Skor dinormalisasi ke hit
  /// terbaik agar skala stabil untuk RRF downstream, lalu dikali pengaruh
  /// importance seperti sebelumnya (0.5 + 0.5 * importance).
  List<MemoryHit> _bm25fSearch(
    Set<String> qTokens, {
    required String? ownerKey,
    required DateTime now,
  }) {
    if (qTokens.isEmpty || facts.isEmpty) return <MemoryHit>[];
    const textWeight = 1.0;
    const kindWeight = 0.6;
    const k1 = 1.2;
    const b = 0.75;

    final visible = <Fact>[];
    for (final f in facts.values) {
      if ((ownerKey != null && f.ownerKey != ownerKey) || f.isExpiredAt(now)) {
        continue;
      }
      visible.add(f);
    }
    if (visible.isEmpty) return <MemoryHit>[];

    final n = visible.length;
    final tfText = <String, Map<String, int>>{};
    final tfKind = <String, Map<String, int>>{};
    final weightedLen = <String, double>{};
    var totalWeightedLen = 0.0;
    for (final f in visible) {
      final textTf = <String, int>{};
      for (final t in _tokenList(f.text)) {
        textTf[t] = (textTf[t] ?? 0) + 1;
      }
      final kindTf = <String, int>{};
      for (final t in _tokenList(f.kind)) {
        kindTf[t] = (kindTf[t] ?? 0) + 1;
      }
      tfText[f.id] = textTf;
      tfKind[f.id] = kindTf;
      final len = textWeight * textTf.length + kindWeight * kindTf.length;
      weightedLen[f.id] = len;
      totalWeightedLen += len;
    }
    final avgdl = totalWeightedLen / n;
    if (avgdl <= 0) return <MemoryHit>[];

    final rawScores = <String, double>{};
    for (final t in qTokens) {
      final tfTextTerm = <String, int>{};
      final tfKindTerm = <String, int>{};
      for (final f in visible) {
        final a = tfText[f.id]![t];
        if (a != null) tfTextTerm[f.id] = a;
        final c = tfKind[f.id]![t];
        if (c != null) tfKindTerm[f.id] = c;
      }
      final df =
          (tfTextTerm.keys.length) +
          (tfKindTerm.keys.where((id) => tfTextTerm[id] == null).length);
      if (df == 0) continue;
      final idf = math.log(1.0 + (n - df + 0.5) / (df + 0.5));
      final ids = {...tfTextTerm.keys, ...tfKindTerm.keys};
      for (final id in ids) {
        final fieldSum =
            textWeight * (tfTextTerm[id] ?? 0) +
            kindWeight * (tfKindTerm[id] ?? 0);
        if (fieldSum <= 0) continue;
        final norm = k1 * (1.0 - b + b * (weightedLen[id] ?? avgdl) / avgdl);
        final gain = fieldSum * (k1 + 1.0) / (fieldSum + norm);
        rawScores[id] = (rawScores[id] ?? 0) + idf * gain;
      }
    }
    if (rawScores.isEmpty) return <MemoryHit>[];
    var maxScore = 0.0;
    for (final v in rawScores.values) {
      if (v > maxScore) maxScore = v;
    }
    if (maxScore <= 0) return const [];

    final hits = <MemoryHit>[];
    final halfLife = recencyHalfLifeDays;
    for (final f in visible) {
      final raw = rawScores[f.id];
      if (raw == null || raw <= 0) continue;
      var score = (raw / maxScore) * (0.5 + 0.5 * f.importance);
      if (halfLife != null && halfLife > 0 && f.createdAt != null) {
        final ageDays =
            now.difference(f.createdAt!.toUtc()).inMilliseconds /
            Duration.millisecondsPerDay;
        score *= math.pow(0.5, ageDays / halfLife).toDouble();
      }
      hits.add(_hit(f, score));
    }
    return hits;
  }

  double _jaccard(String a, String b) {
    final ta = _tokens(a);
    final tb = _tokens(b);
    if (ta.isEmpty && tb.isEmpty) return 1;
    final inter = ta.intersection(tb).length;
    final union = ta.union(tb).length;
    return union == 0 ? 0 : inter / union;
  }
}
