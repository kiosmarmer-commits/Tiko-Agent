import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'fts_index.dart';
import 'memory_validation.dart';

int _tmpSeq = 0;

/// Disk-backed MemoryStore (AGD-04). Messages + facts as JSON files.
class PersistentMemoryStore
    implements
        MemoryStore,
        OwnerScopedMemoryStore,
        MemoryFactDeleter,
        MemoryFactReview,
        MemoryFactEditor {
  PersistentMemoryStore({
    required this.dataDir,
    this.vectorIndex,
    this.embedder,
    this.maxFacts = 5000,
  }) {
    Directory(dataDir).createSync(recursive: true);
    Directory(p.join(dataDir, 'messages')).createSync(recursive: true);
    fts = FtsIndex(p.join(dataDir, 'fts.json'));
    _ready = _initialize();
  }

  late final FtsIndex fts;
  late final Future<void> _ready;

  Future<void> _initialize() async {
    await fts.load();
    await _loadFacts();
  }

  final String dataDir;
  final VectorIndex? vectorIndex;
  final Future<List<double>> Function(String text)? embedder;
  final int maxFacts;
  final _uuid = const Uuid();

  final Map<String, Fact> facts = {};
  final Map<String, List<Message>> _msgCache = {};
  final Map<String, List<double>> _vectors = {};

  String get _factsPath => p.join(dataDir, 'facts.json');

  Future<void> _loadFacts() async {
    final f = File(_factsPath);
    if (!f.existsSync()) return;
    try {
      if (f.lengthSync() > 8 * 1024 * 1024) {
        throw const FormatException('memory facts file exceeds 8 MiB');
      }
      final list = jsonDecode(f.readAsStringSync()) as List<dynamic>;
      for (final raw in list) {
        try {
          final m = raw as Map<String, dynamic>;
          final fact = Fact(
            id: m['id'] as String,
            text: m['text'] as String,
            kind: m['kind'] as String? ?? 'fact',
            importance: (m['importance'] as num?)?.toDouble() ?? 0.5,
            sourceSession: m['source_session'] as String?,
            ownerKey: m['owner_key'] as String?,
            createdAt:
                DateTime.tryParse(m['created_at'] as String? ?? '')?.toUtc() ??
                ((m['ttl_days'] as int?) != null
                    ? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)
                    : null),
            provenance: Fact.provenanceFromName(m['provenance']),
            confidence: (m['confidence'] as num?)?.toDouble() ?? 0.7,
            ttlDays: m['ttl_days'] as int?,
            state: m['state'] as String? ?? 'active',
            validFrom: DateTime.tryParse(
              m['valid_from'] as String? ?? '',
            )?.toUtc(),
            validUntil: DateTime.tryParse(
              m['valid_until'] as String? ?? '',
            )?.toUtc(),
          );
          facts[fact.id] = fact;
          fts.upsert(fact.id, fact.text);
          final emb = m['embedding'];
          if (emb is List && emb.isNotEmpty) {
            _vectors[fact.id] = emb.map((e) => (e as num).toDouble()).toList();
          }
        } catch (e) {
          // Entri korup dilewati: fakta lain yang valid tetap dimuat,
          // karantina hanya untuk file yang tidak bisa di-decode sama sekali.
          stderr.writeln('persistent_store: entri fakta korup dilewati: $e');
        }
      }
      await _warmupVectorIndex();
    } catch (_) {
      final corrupt = File('$_factsPath.corrupt');
      try {
        if (corrupt.existsSync()) corrupt.deleteSync();
        f.renameSync(corrupt.path);
      } catch (_) {
        // Preserve the original file if quarantine cannot be completed.
      }
    }
  }

  Future<void> _saveFacts() async {
    final list = facts.values
        .map(
          (f) => {
            'id': f.id,
            'text': f.text,
            'kind': f.kind,
            'importance': f.importance,
            'source_session': f.sourceSession,
            'owner_key': f.ownerKey,
            'created_at': f.createdAt?.toUtc().toIso8601String(),
            'provenance': f.provenance.name,
            'confidence': f.confidence,
            'ttl_days': f.ttlDays,
            'state': f.state,
            'valid_from': f.validFrom?.toUtc().toIso8601String(),
            'valid_until': f.validUntil?.toUtc().toIso8601String(),
            if (_vectors[f.id] != null) 'embedding': _vectors[f.id],
          },
        )
        .toList();
    final target = File(_factsPath);
    final temp = File(
      '$_factsPath.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp',
    );
    await temp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(list),
      flush: true,
    );
    try {
      await temp.rename(target.path);
    } on FileSystemException {
      final backup = File('$_factsPath.bak');
      var movedOld = false;
      try {
        if (await target.exists()) {
          if (await backup.exists()) await backup.delete();
          await target.rename(backup.path);
          movedOld = true;
        }
        await temp.rename(target.path);
        if (movedOld && await backup.exists()) await backup.delete();
      } catch (_) {
        if (movedOld && !await target.exists() && await backup.exists()) {
          await backup.rename(target.path);
        }
        rethrow;
      }
    }
  }

  String _msgPath(String sessionId) {
    final safe = sessionId.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return p.join(dataDir, 'messages', '$safe.jsonl');
  }

  @override
  Future<void> addMessage(Message m) async {
    await _ready;
    final list = _msgCache.putIfAbsent(m.sessionId, () => []);
    list.add(m);
    final file = File(_msgPath(m.sessionId));
    await file.writeAsString(
      '${jsonEncode({'session_id': m.sessionId, 'role': m.role, 'content': m.content, 'tool_name': m.toolName, 'created_at': m.createdAt.toUtc().toIso8601String()})}\n',
      mode: FileMode.append,
    );
  }

  Future<List<Message>> loadMessages(
    String sessionId, {
    int limit = 100,
  }) async {
    await _ready;
    if (_msgCache.containsKey(sessionId)) {
      final all = _msgCache[sessionId]!;
      return all.length <= limit
          ? List.from(all)
          : all.sublist(all.length - limit);
    }
    final file = File(_msgPath(sessionId));
    if (!await file.exists()) return [];
    final out = <Message>[];
    for (final line in await file.readAsLines()) {
      if (line.trim().isEmpty) continue;
      try {
        final m = jsonDecode(line) as Map<String, dynamic>;
        final storedSessionId = m['session_id'];
        // The legacy filename sanitizer is not injective. Rows without an
        // exact session_id cannot be attributed safely and must fail closed.
        if (storedSessionId is! String || storedSessionId != sessionId) {
          continue;
        }
        out.add(
          Message(
            sessionId: storedSessionId,
            role: m['role'] as String? ?? 'user',
            content: m['content'] as String? ?? '',
            toolName: m['tool_name'] as String?,
          ),
        );
      } catch (e) {
        stderr.writeln('persistent_store: baris pesan korup dilewati: $e');
      }
    }
    _msgCache[sessionId] = out;
    return out.length <= limit ? out : out.sublist(out.length - limit);
  }

  @override
  Future<void> upsertFact(Fact f) async {
    await _ready;
    validateMemoryFactText(f.text);

    for (final existing in facts.values) {
      if (existing.ownerKey == f.ownerKey &&
          _jaccard(existing.text, f.text) > 0.85) {
        // Fase 52 — S5 (docs/33 §4): konten pemenang konflik ditentukan
        // provenance trust (lebih tinggi menang; seri → terbaru);
        // provenance tersimpan tetap konservatif via _mergeProvenance.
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
        fts.upsert(existing.id, conflict.winner.text);
        await fts.save();
        await _saveFacts();
        await _maybeEmbed(existing.id, conflict.winner.text);
        return;
      }
    }
    final id = f.id.isEmpty ? _uuid.v4() : f.id;
    facts[id] = Fact(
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
    if (facts.length > maxFacts) {
      final sorted = facts.values.toList()
        ..sort((a, b) => a.importance.compareTo(b.importance));
      final excess = facts.length - maxFacts;
      for (var i = 0; i < excess; i++) {
        facts.remove(sorted[i].id);
      }
    }
    fts.upsert(id, f.text);
    await fts.save();
    await _saveFacts();
    await _maybeEmbed(id, f.text);
  }

  Future<void> _maybeEmbed(String id, String text) async {
    if (vectorIndex == null || embedder == null) return;
    final v = await embedder!(text);
    if (v.isEmpty) return;
    await vectorIndex!.upsert(id, v, {
      'text': text,
      'owner_key': facts[id]?.ownerKey,
    });
    _vectors[id] = v;
    await _saveFacts();
  }

  /// Rebuilds the in-memory vector index from embeddings persisted in the
  /// facts JSON, so restarts do not need to re-embed every fact.
  Future<void> _warmupVectorIndex() async {
    if (vectorIndex == null) return;
    for (final entry in _vectors.entries) {
      final fact = facts[entry.key];
      if (fact == null || entry.value.isEmpty) continue;
      await vectorIndex!.upsert(entry.key, entry.value, {
        'text': fact.text,
        'owner_key': fact.ownerKey,
      });
    }
  }

  @override
  Future<List<MemoryHit>> search(String query, {int k = 8}) async {
    return _search(query, k: k);
  }

  @override
  Future<List<MemoryHit>> searchForOwner(
    String query, {
    required String ownerKey,
    int k = 8,
  }) async {
    if (ownerKey.trim().isEmpty) return const [];
    return _search(query, k: k, ownerKey: ownerKey);
  }

  /// F25 bi-temporal — retrieval point-in-time: hanya fakta yang valid pada
  /// [at] (event-time); fakta ter-supersede (valid_until diset) tetap dapat
  /// dilihat untuk waktu sebelum batas tersebut.
  Future<List<MemoryHit>> searchAt(
    String query, {
    required DateTime at,
    int k = 8,
    String? ownerKey,
  }) async {
    if (ownerKey != null && ownerKey.trim().isEmpty) return const [];
    return _search(query, k: k, ownerKey: ownerKey, at: at);
  }

  /// F25 — tandai fakta [id] berhenti berlaku mulai [asOf] (default
  /// sekarang) tanpa menghapusnya: sejarah tetap dapat ditanyakan via
  /// [searchAt]. Mengembalikan false bila id tidak ditemukan.
  Future<bool> invalidateFact(String id, {DateTime? asOf}) async {
    await _ready;
    final existing = facts[id];
    if (existing == null) return false;
    facts[id] = Fact(
      id: existing.id,
      text: existing.text,
      kind: existing.kind,
      importance: existing.importance,
      sourceSession: existing.sourceSession,
      ownerKey: existing.ownerKey,
      createdAt: existing.createdAt,
      provenance: existing.provenance,
      confidence: existing.confidence,
      ttlDays: existing.ttlDays,
      state: existing.state,
      validFrom: existing.validFrom,
      validUntil: (asOf ?? DateTime.now().toUtc()).toUtc(),
    );
    await _saveFacts();
    return true;
  }

  Future<List<MemoryHit>> _search(
    String query, {
    required int k,
    String? ownerKey,
    DateTime? at,
  }) async {
    await _ready;
    final now = DateTime.now().toUtc();
    final asOf = at ?? now;
    final qTokens = _tokens(query);
    final textHits = <MemoryHit>[];
    // FTS inverted index first
    for (final h in fts.search(query, k: facts.length)) {
      final fact = facts[h.id];
      if (fact != null &&
          (ownerKey == null || fact.ownerKey == ownerKey) &&
          !fact.isExpiredAt(now) &&
          fact.isActiveAt(asOf)) {
        textHits.add(_hit(fact, h.score * (0.5 + 0.5 * fact.importance)));
      }
    }
    // fallback scan if sparse
    if (textHits.length < k) {
      for (final f in facts.values) {
        if ((ownerKey != null && f.ownerKey != ownerKey) ||
            f.isExpiredAt(now) ||
            !f.isActiveAt(asOf)) {
          continue;
        }
        if (textHits.any((h) => h.id == f.id)) continue;
        final score =
            _bm25ish(qTokens, _tokens(f.text)) * (0.5 + 0.5 * f.importance);
        if (score > 0) {
          textHits.add(_hit(f, score));
        }
      }
    }
    textHits.sort((a, b) => b.score.compareTo(a.score));

    if (vectorIndex != null && embedder != null && query.trim().isNotEmpty) {
      final emb = await embedder!(query);
      if (emb.isNotEmpty) {
        final vHits = await vectorIndex!.topK(emb, k);
        final scopedVectorHits = vHits.where((v) {
          final fact = facts[v.id];
          return fact != null &&
              (ownerKey == null || fact.ownerKey == ownerKey) &&
              !fact.isExpiredAt(now) &&
              fact.isActiveAt(asOf);
        }).toList();
        final vecAsMem = scopedVectorHits
            .map(
              (v) => MemoryHit(
                id: v.id,
                text: (v.meta['text'] as String?) ?? facts[v.id]?.text ?? v.id,
                score: v.score,
                provenance: facts[v.id]?.provenance ?? Provenance.unknown,
                confidence: facts[v.id]?.confidence ?? 0.5,
                state: facts[v.id]?.state ?? 'pending',
                ttlDays: facts[v.id]?.ttlDays,
                ownerKey: facts[v.id]?.ownerKey,
                createdAt: facts[v.id]?.createdAt,
              ),
            )
            .toList();
        return _rrf([textHits, vecAsMem], top: k);
      }
    }
    return textHits.take(k).toList();
  }

  @override
  Future<void> afterTurn(Session session) async {
    // Explicit user memory is captured in AgentLoop through the safety wrapper.
  }

  /// Delete a fact from the JSON store and its text index atomically enough
  /// to recover from a process interruption on the next load.
  @override
  Future<Fact?> factById(String id) async {
    await _ready;
    return facts[id];
  }

  @override
  Future<bool> reviewFact(
    String id, {
    required String state,
    Provenance? provenance,
  }) async {
    await _ready;
    final existing = facts[id];
    if (existing == null) return false;
    facts[id] = factWithReview(
      existing,
      state: state,
      provenance: provenance,
    );
    await _saveFacts();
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
    await _ready;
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
    final index = vectorIndex;
    if (index is VectorIndexRemover) {
      await (index as VectorIndexRemover).remove(id);
    }
    _vectors.remove(id);
    facts[id] = updated;
    fts.upsert(id, updated.text);
    await fts.save();
    await _saveFacts();
    if (index != null && embedder != null) {
      await _maybeEmbed(id, updated.text);
    }
    return true;
  }

  @override
  Future<bool> deleteFact(String id) async {
    await _ready;
    if (facts.remove(id) == null) return false;
    fts.remove(id);
    _vectors.remove(id);
    final index = vectorIndex;
    if (index is VectorIndexRemover) {
      await (index as VectorIndexRemover).remove(id);
    }
    await fts.save();
    await _saveFacts();
    return true;
  }

  List<MemoryHit> _rrf(
    List<List<MemoryHit>> rankings, {
    int k = 60,
    int top = 8,
  }) {
    final scores = <String, double>{};
    final texts = <String, String>{};
    for (final ranking in rankings) {
      for (var i = 0; i < ranking.length; i++) {
        final h = ranking[i];
        scores[h.id] = (scores[h.id] ?? 0) + 1.0 / (k + i + 1);
        texts[h.id] = h.text;
      }
    }
    final merged =
        scores.entries
            .map(
              (e) => MemoryHit(
                id: e.key,
                text: texts[e.key] ?? e.key,
                score: e.value,
                provenance: facts[e.key]?.provenance ?? Provenance.unknown,
                confidence: facts[e.key]?.confidence ?? 0.5,
                state: facts[e.key]?.state ?? 'pending',
                ttlDays: facts[e.key]?.ttlDays,
                ownerKey: facts[e.key]?.ownerKey,
                createdAt: facts[e.key]?.createdAt,
              ),
            )
            .toList()
          ..sort((a, b) => b.score.compareTo(a.score));
    return merged.take(top).toList();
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
    // An explicit new user confirmation may rehabilitate a legacy record
    // whose origin was not captured. Unknown data must never be upgraded by
    // an agent, web page, MCP server, or other imported source.
    if (a == Provenance.unknown &&
        (b == Provenance.user || b == Provenance.trustedConfig)) {
      return b;
    }
    if (a == Provenance.unknown || b == Provenance.unknown) {
      return Provenance.unknown;
    }
    const order = <Provenance>[
      Provenance.web,
      Provenance.email,
      Provenance.mcp,
      Provenance.localFile,
      Provenance.agent,
      Provenance.memory,
      Provenance.user,
      Provenance.trustedConfig,
    ];
    for (final candidate in order) {
      if (a == candidate || b == candidate) return candidate;
    }
    return Provenance.unknown;
  }

  Set<String> _tokens(String s) => unicodeTokenSet(
        s,
        cjkBigrams: true,
        minLength: 2,
        preserveUnderscore: true,
      );

  double _jaccard(String a, String b) {
    final ta = _tokens(a);
    final tb = _tokens(b);
    if (ta.isEmpty || tb.isEmpty) return 0;
    return ta.intersection(tb).length / ta.union(tb).length;
  }

  double _bm25ish(Set<String> q, Set<String> doc) {
    if (q.isEmpty || doc.isEmpty) return 0;
    return q.intersection(doc).length / q.length;
  }
}
