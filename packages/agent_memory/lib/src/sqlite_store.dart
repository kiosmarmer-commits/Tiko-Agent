import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';
import 'package:sqlite3/sqlite3.dart' hide Session;
import 'package:uuid/uuid.dart';

import 'drift_schema.dart';
import 'memory_validation.dart';
import 'sqlite_loader.dart';
import 'sqlite_vec_index.dart';

/// SQLite + FTS5 MemoryStore (AGD-04). Falls back if native lib missing.
///
/// Retrieval fuses FTS5 BM25 and vector cosine rankings with Reciprocal Rank
/// Fusion (FR-10 / ALG-03), matching the fusion already used by
/// [InMemoryStore] and [PersistentMemoryStore].
class SqliteMemoryStore
    implements
        MemoryStore,
        OwnerScopedMemoryStore,
        MemoryFactDeleter,
        MemoryFactReview,
        MemoryFactEditor {
  SqliteMemoryStore._(this.db, {this.vectorIndex, this.embedder});

  final Database db;

  /// Active vector index. Mutable so the host can attach a durable
  /// [SqliteVecIndex] after open; the in-memory warm-up is skipped for
  /// durable indexes because they read the `embeddings` table directly.
  VectorIndex? vectorIndex;
  final Future<List<double>> Function(String text)? embedder;
  final _uuid = const Uuid();

  /// RRF smoothing constant (FR-10): standard value 60.
  static const int rrfK = 60;

  static Future<SqliteMemoryStore?> tryOpen(
    String dbPath, {
    VectorIndex? vectorIndex,
    Future<List<double>> Function(String text)? embedder,
  }) async {
    try {
      ensureSqliteLoader();
      await File(dbPath).parent.create(recursive: true);
      final db = sqlite3.open(dbPath);
      final store = SqliteMemoryStore._(
        db,
        vectorIndex: vectorIndex,
        embedder: embedder,
      );
      store._migrate();
      await store._warmupVectorIndex();
      return store;
    } catch (e) {
      stderr.writeln(
        'SqliteMemoryStore unavailable: $e — use PersistentMemoryStore',
      );
      return null;
    }
  }

  void _migrate() {
    DriftStyleMigrations.migrate(db);
    _ensureFtsTriggers();
  }

  /// Sinkronisasi facts_fts (external-content) via trigger — jalur lain yang
  /// mengubah facts (mis. tool memory_update) tidak lagi berisiko membuat
  /// indeks FTS basi. Bila trigger aktif, sinkronisasi manual di
  /// [upsertFact]/[deleteFact] dilewati agar tidak double-index.
  bool _ftsTriggersActive = false;

  void _ensureFtsTriggers() {
    try {
      db.execute(
        'CREATE TRIGGER IF NOT EXISTS facts_fts_ai AFTER INSERT ON facts '
        'BEGIN '
        'INSERT INTO facts_fts(rowid, text) VALUES (new.rowid, new.text); '
        'END',
      );
      db.execute(
        'CREATE TRIGGER IF NOT EXISTS facts_fts_ad AFTER DELETE ON facts '
        'BEGIN '
        "INSERT INTO facts_fts(facts_fts, rowid, text) "
        "VALUES('delete', old.rowid, old.text); "
        'END',
      );
      db.execute(
        'CREATE TRIGGER IF NOT EXISTS facts_fts_au AFTER UPDATE OF text ON facts '
        'BEGIN '
        "INSERT INTO facts_fts(facts_fts, rowid, text) "
        "VALUES('delete', old.rowid, old.text); "
        'INSERT INTO facts_fts(rowid, text) VALUES (new.rowid, new.text); '
        'END',
      );
      final active = db.select(
        "SELECT count(*) AS n FROM sqlite_master WHERE type = 'trigger' "
        "AND name IN ('facts_fts_ai', 'facts_fts_ad', 'facts_fts_au')",
      );
      _ftsTriggersActive = (active.first['n'] as int? ?? 0) == 3;
    } catch (_) {
      _ftsTriggersActive = false; // FTS5 mungkin tidak tersedia — manual sync.
    }
  }

  @override
  Future<void> addMessage(Message m) async {
    final id = _uuid.v4();
    db.execute(
      'INSERT INTO messages (id, session_id, role, content, tool_name, created_at) VALUES (?,?,?,?,?,?)',
      [
        id,
        m.sessionId,
        m.role,
        m.content,
        m.toolName,
        m.createdAt.toUtc().toIso8601String(),
      ],
    );
  }

  @override
  Future<void> upsertFact(Fact f) async {
    validateMemoryFactText(f.text);

    // dedup by simple equality
    final existing = db.select(
      'SELECT id, text, importance, provenance, confidence, ttl_days, state, owner_key, created_at, valid_from, valid_until FROM facts WHERE text = ? AND owner_key IS ? LIMIT 1',
      [f.text, f.ownerKey],
    );
    if (existing.isNotEmpty) {
      final id = existing.first['id'] as String;
      final imp = (existing.first['importance'] as num).toDouble();
      final newImp = f.importance > imp ? f.importance : imp;
      // Bi-temporal (F25): validity lama dipertahankan kecuali fakta baru
      // membawanya eksplisit — dedupe tidak boleh menghapus riwayat.
      final exFrom = DateTime.tryParse(
        existing.first['valid_from']?.toString() ?? '',
      )?.toUtc();
      final exUntil = DateTime.tryParse(
        existing.first['valid_until']?.toString() ?? '',
      )?.toUtc();
      db.execute(
        'UPDATE facts SET importance = ?, provenance = ?, confidence = ?, ttl_days = ?, state = ?, owner_key = ?, valid_from = ?, valid_until = ? WHERE id = ?',
        [
          newImp,
          _mergeProvenance(
            Fact.provenanceFromName(existing.first['provenance']),
            f.provenance,
          ).name,
          f.confidence <
                  ((existing.first['confidence'] as num?)?.toDouble() ?? 0.7)
              ? f.confidence
              : ((existing.first['confidence'] as num?)?.toDouble() ?? 0.7),
          f.ttlDays ?? existing.first['ttl_days'],
          f.state == 'active' && existing.first['state'] == 'active'
              ? 'active'
              : 'pending',
          f.ownerKey,
          (f.validFrom ?? exFrom)?.toIso8601String(),
          (f.validUntil ?? exUntil)?.toIso8601String(),
          id,
        ],
      );
      return;
    }

    final id = f.id.isEmpty ? _uuid.v4() : f.id;
    db.execute(
      'INSERT INTO facts (id, text, kind, importance, source_session, created_at, provenance, confidence, ttl_days, state, owner_key, valid_from, valid_until) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        id,
        f.text,
        f.kind,
        f.importance,
        f.sourceSession,
        (f.createdAt ?? DateTime.now().toUtc()).toIso8601String(),
        f.provenance.name,
        f.confidence,
        f.ttlDays,
        f.state,
        f.ownerKey,
        f.validFrom?.toIso8601String(),
        f.validUntil?.toIso8601String(),
      ],
    );
    try {
      if (!_ftsTriggersActive) {
        db.execute(
          'INSERT INTO facts_fts(rowid, text) SELECT rowid, text FROM facts WHERE id = ?',
          [id],
        );
      }
    } catch (e) {
      stderr.writeln('sqlite_store: backfill facts_fts gagal: $e');
    }

    if (vectorIndex != null && embedder != null) {
      final v = await embedder!(f.text);
      if (v.isNotEmpty) {
        await vectorIndex!.upsert(id, v, {
          'text': f.text,
          'owner_key': f.ownerKey,
        });
        _persistEmbedding(id, v, {'text': f.text, 'owner_key': f.ownerKey});
      }
    }
  }

  /// Stores [vector] in the durable `embeddings` table so the in-memory
  /// index can be rebuilt on restart without re-embedding every fact.
  void _persistEmbedding(
    String id,
    List<double> vector,
    Map<String, Object?> meta,
  ) {
    try {
      final blob = Float32List.fromList(vector).buffer.asUint8List();
      db.execute(
        'INSERT OR REPLACE INTO embeddings (id, dim, vector, meta_json) VALUES (?,?,?,?)',
        [id, vector.length, blob, jsonEncode(meta)],
      );
    } catch (_) {
      // Vector persistence is best-effort; retrieval still works via FTS.
    }
  }

  /// Rebuilds the in-memory vector index from the durable `embeddings` table.
  Future<void> _warmupVectorIndex() async {
    if (vectorIndex == null) return;
    if (vectorIndex is SqliteVecIndex) {
      // Durable index reads the embeddings table directly — nothing to warm.
      return;
    }
    try {
      final rows = db.select('SELECT id, vector, meta_json FROM embeddings');
      for (final r in rows) {
        final blob = r['vector'];
        if (blob is! Uint8List || blob.isEmpty) continue;
        final values = Float32List.view(
          blob.buffer,
          blob.offsetInBytes,
          blob.length ~/ Float32List.bytesPerElement,
        );
        Map<String, Object?> meta = const {};
        final metaJson = r['meta_json'];
        if (metaJson is String && metaJson.isNotEmpty) {
          try {
            meta = jsonDecode(metaJson) as Map<String, Object?>;
          } catch (_) {} // best-effort
        }
        await vectorIndex!.upsert(r['id'] as String, values.toList(), meta);
      }
    } catch (_) {
      // Embeddings table may not exist in older databases.
    }
  }

  @override
  Future<List<MemoryHit>> search(String query, {int k = 8}) =>
      _search(query, k: k);

  @override
  Future<List<MemoryHit>> searchForOwner(
    String query, {
    required String ownerKey,
    int k = 8,
  }) {
    if (ownerKey.trim().isEmpty) return Future.value(const []);
    return _search(query, k: k, ownerKey: ownerKey);
  }

  /// F25 bi-temporal — retrieval point-in-time: hanya fakta yang **valid
  /// pada [at]** (event-time), bukan sekarang. Memungkinkan jawaban atas
  /// "apa yang benar waktu itu" setelah fakta lama di-supersede via
  /// [invalidateFact] (baris tidak dihapus, `valid_until` diset).
  Future<List<MemoryHit>> searchAt(
    String query, {
    required DateTime at,
    int k = 8,
    String? ownerKey,
  }) => _search(query, k: k, ownerKey: ownerKey, at: at);

  /// F25 — tandai fakta [id] berhenti berlaku mulai [asOf] (default
  /// sekarang) **tanpa menghapus barisnya**: sejarah tetap dapat ditanyakan
  /// via [searchAt]. Mengembalikan false bila id tidak ditemukan.
  Future<bool> invalidateFact(String id, {DateTime? asOf}) async {
    final rows = db.select('SELECT id FROM facts WHERE id = ? LIMIT 1', [id]);
    if (rows.isEmpty) return false;
    final until = (asOf ?? DateTime.now().toUtc()).toIso8601String();
    db.execute('UPDATE facts SET valid_until = ? WHERE id = ?', [until, id]);
    return true;
  }

  Future<List<MemoryHit>> _search(
    String query, {
    required int k,
    String? ownerKey,
    DateTime? at,
  }) async {
    final now = DateTime.now().toUtc();
    // Parameter temporal SQL: null = perilaku lama ('now'); searchAt pakai
    // titik waktu eksplisit untuk TTL dan validity event-time.
    final asOfParam = at?.toIso8601String() ?? 'now';

    // Ranked list #1 — FTS5 BM25 (rank 1 = best; lower bm25 is better).
    final ftsRanked = <MemoryHit>[];
    var ftsFailed = false;
    try {
      final rows = db.select(
        '''
        SELECT f.id, f.text, f.importance, f.provenance,
               f.confidence, f.ttl_days, f.state, f.owner_key, f.created_at,
               f.valid_from, f.valid_until,
               bm25(facts_fts) AS rank
        FROM facts_fts
        JOIN facts f ON f.rowid = facts_fts.rowid
        WHERE facts_fts MATCH ?
          AND (? IS NULL OR f.owner_key = ?)
          AND (f.ttl_days IS NULL OR datetime(f.created_at, '+' || f.ttl_days || ' days') > datetime(?))
          AND (f.valid_from IS NULL OR datetime(f.valid_from) <= datetime(?))
          AND (f.valid_until IS NULL OR datetime(f.valid_until) > datetime(?))
        ORDER BY rank
        LIMIT ?
        ''',
        [query, ownerKey, ownerKey, asOfParam, asOfParam, asOfParam, k],
      );
      for (final r in rows) {
        final imp = (r['importance'] as num?)?.toDouble() ?? 0.5;
        final rank = (r['rank'] as num?)?.toDouble() ?? 0;
        // bm25: lower is better → invert
        ftsRanked.add(
          MemoryHit(
            id: r['id'] as String,
            text: r['text'] as String,
            score: (1.0 / (1.0 + rank.abs())) * (0.5 + 0.5 * imp),
            provenance: Fact.provenanceFromName(r['provenance']),
            confidence: (r['confidence'] as num?)?.toDouble() ?? 0.7,
            state: r['state'] as String? ?? 'active',
            ttlDays: r['ttl_days'] as int?,
            ownerKey: r['owner_key'] as String?,
            createdAt: DateTime.tryParse(
              r['created_at'] as String? ?? '',
            )?.toUtc(),
          ),
        );
      }
    } catch (_) {
      ftsFailed = true;
      final likePattern = '%${_escapeLike(query)}%';
      final rows = db.select(
        '''SELECT id, text, importance, provenance, confidence, ttl_days, state, owner_key, created_at, valid_from, valid_until
           FROM facts WHERE text LIKE ? ESCAPE '\\' AND (? IS NULL OR owner_key = ?)
           AND (ttl_days IS NULL OR datetime(created_at, '+' || ttl_days || ' days') > datetime(?))
           AND (valid_from IS NULL OR datetime(valid_from) <= datetime(?))
           AND (valid_until IS NULL OR datetime(valid_until) > datetime(?))
           ORDER BY importance DESC, created_at DESC
           LIMIT ?''',
        [likePattern, ownerKey, ownerKey, asOfParam, asOfParam, asOfParam, k],
      );
      for (final r in rows) {
        ftsRanked.add(
          MemoryHit(
            id: r['id'] as String,
            text: r['text'] as String,
            score: 0.5 * ((r['importance'] as num?)?.toDouble() ?? 0.5),
            provenance: Fact.provenanceFromName(r['provenance']),
            confidence: (r['confidence'] as num?)?.toDouble() ?? 0.7,
            state: r['state'] as String? ?? 'active',
            ttlDays: r['ttl_days'] as int?,
            ownerKey: r['owner_key'] as String?,
            createdAt: DateTime.tryParse(
              r['created_at'] as String? ?? '',
            )?.toUtc(),
          ),
        );
      }
    }
    if (!ftsFailed && ftsRanked.isEmpty) {
      ftsRanked.addAll(
        _fallbackTextSearch(
          query,
          ownerKey: ownerKey,
          asOf: at ?? now,
          k: k,
        ),
      );
    }

    // Ranked list #2 — vector cosine similarity (rank 1 = best).
    final vecRanked = <MemoryHit>[];
    if (vectorIndex != null && embedder != null && query.trim().isNotEmpty) {
      try {
        final emb = await embedder!(query);
        if (emb.isNotEmpty) {
          final vHits = await vectorIndex!.topK(emb, k);
          final asOf = at ?? now;
          // T5: satu SELECT IN(...) untuk semua hit — bukan 1 SELECT per hit.
          final byId = <String, Map<String, dynamic>>{};
          if (vHits.isNotEmpty) {
            final placeholders = List.filled(vHits.length, '?').join(',');
            final factRows = db.select(
              'SELECT id, text, provenance, confidence, state, owner_key, created_at, ttl_days, valid_from, valid_until FROM facts WHERE id IN ($placeholders)',
              [for (final v in vHits) v.id],
            );
            for (final r in factRows) {
              byId[r['id'] as String] = r;
            }
          }
          for (final v in vHits) {
            if (vecRanked.any((h) => h.id == v.id)) continue;
            final row = byId[v.id];
            if (row == null) continue;
            final owner = row['owner_key'] as String?;
            if (ownerKey != null && owner != ownerKey) continue;
            final createdAt = DateTime.tryParse(
              row['created_at']?.toString() ?? '',
            )?.toUtc();
            final ttl = row['ttl_days'] as int?;
            // TTL dievaluasi pada titik waktu kueri yang sama dengan jalur
            // FTS/LIKE (asOf) — bukan `now` — agar klaim bi-temporal
            // [searchAt] konsisten di kedua ranking.
            if (ttl != null &&
                createdAt != null &&
                !createdAt.add(Duration(days: ttl)).isAfter(asOf)) {
              continue;
            }
            // Validity event-time (F25) dievaluasi di Dart — format kolom
            // legacy tidak selalu dapat dibandingkan lewat datetime() SQL.
            final vFrom = DateTime.tryParse(
              row['valid_from']?.toString() ?? '',
            )?.toUtc();
            final vUntil = DateTime.tryParse(
              row['valid_until']?.toString() ?? '',
            )?.toUtc();
            if (vFrom != null && asOf.isBefore(vFrom)) continue;
            if (vUntil != null && !asOf.isBefore(vUntil)) continue;
            vecRanked.add(
              MemoryHit(
                id: v.id,
                text:
                    (v.meta['text'] as String?) ??
                    (row['text'] as String? ?? v.id),
                score: v.score,
                provenance: Fact.provenanceFromName(
                  row['provenance'] as String?,
                ),
                confidence: (row['confidence'] as num?)?.toDouble() ?? 0.7,
                state: row['state'] as String? ?? 'active',
                ttlDays: ttl,
                ownerKey: owner,
                createdAt: createdAt,
              ),
            );
          }
        }
      } catch (_) {
        // Vector retrieval is best-effort: embedding or index failure must
        // not take the text search down with it.
      }
    }

    // FR-10 / ALG-03 — Reciprocal Rank Fusion of both rankings.
    // RRF(d) = Σ_m 1 / (rrfK + r_m(d)) with 1-based rank r_m. Ranks from two
    // incomparable scoring systems (BM25 distance vs cosine similarity) are
    // never mixed as raw scores; they fuse only through this rank formula.
    if (ftsRanked.isEmpty && vecRanked.isEmpty) return const [];
    if (vecRanked.isEmpty) return ftsRanked.take(k).toList();
    if (ftsRanked.isEmpty) return vecRanked.take(k).toList();
    return _rrf([ftsRanked, vecRanked], top: k);
  }

  List<MemoryHit> _fallbackTextSearch(
    String query, {
    required String? ownerKey,
    required DateTime asOf,
    required int k,
  }) {
    final queryTokens = unicodeTokenSet(query, cjkBigrams: true);
    if (queryTokens.isEmpty || k < 1) return const [];
    final rows = db.select(
      '''SELECT id, text, importance, provenance, confidence, ttl_days, state, owner_key, created_at, valid_from, valid_until
         FROM facts ORDER BY id''',
    );
    final hits = <MemoryHit>[];
    for (final row in rows) {
      final owner = row['owner_key'] as String?;
      if (ownerKey != null && owner != ownerKey) continue;
      final createdAt = DateTime.tryParse(
        row['created_at']?.toString() ?? '',
      )?.toUtc();
      final ttlDays = row['ttl_days'] as int?;
      if (ttlDays != null &&
          (createdAt == null ||
              !createdAt.add(Duration(days: ttlDays)).isAfter(asOf))) {
        continue;
      }
      final validFrom = DateTime.tryParse(
        row['valid_from']?.toString() ?? '',
      )?.toUtc();
      final validUntil = DateTime.tryParse(
        row['valid_until']?.toString() ?? '',
      )?.toUtc();
      if (validFrom != null && asOf.isBefore(validFrom)) continue;
      if (validUntil != null && !asOf.isBefore(validUntil)) continue;
      final text = row['text'] as String? ?? '';
      final textTokens = unicodeTokenSet(text, cjkBigrams: true);
      final overlap = queryTokens.where(textTokens.contains).length;
      if (overlap == 0) continue;
      final importance = (row['importance'] as num?)?.toDouble() ?? 0.5;
      hits.add(
        MemoryHit(
          id: row['id'] as String,
          text: text,
          score: (overlap / queryTokens.length) *
              (0.5 + 0.5 * importance),
          provenance: Fact.provenanceFromName(row['provenance']),
          confidence: (row['confidence'] as num?)?.toDouble() ?? 0.7,
          state: row['state'] as String? ?? 'active',
          ttlDays: ttlDays,
          ownerKey: owner,
          createdAt: createdAt,
        ),
      );
    }
    hits.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.id.compareTo(b.id);
    });
    return hits.take(k).toList();
  }

  /// Reciprocal Rank Fusion — same formula as [InMemoryStore] and
  /// [PersistentMemoryStore]: score(d) = Σ 1 / (k + rank), rank 1-based.
  List<MemoryHit> _rrf(
    List<List<MemoryHit>> rankings, {
    int k = rrfK,
    int top = 8,
  }) {
    final score = <String, double>{};
    final byId = <String, MemoryHit>{};
    for (final r in rankings) {
      for (var i = 0; i < r.length; i++) {
        final id = r[i].id;
        byId.putIfAbsent(id, () => r[i]);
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

  @override
  Future<void> afterTurn(Session session) async {
    // Explicit user memory is captured in AgentLoop through the safety wrapper.
  }

  Future<List<Map<String, dynamic>>> listFacts({int limit = 50}) async {
    final rows = db.select(
      '''SELECT id, text, kind, importance, provenance, confidence,
                ttl_days, state, owner_key, created_at, valid_from, valid_until
         FROM facts
         WHERE (ttl_days IS NULL OR
                datetime(created_at, '+' || ttl_days || ' days') > datetime('now'))
         ORDER BY importance DESC LIMIT ?''',
      [limit],
    );
    return rows
        .map(
          (r) => {
            'id': r['id'],
            'text': r['text'],
            'kind': r['kind'],
            'importance': r['importance'],
            'provenance': r['provenance'],
            'confidence': r['confidence'],
            'ttl_days': r['ttl_days'],
            'state': r['state'],
            'owner_key': r['owner_key'],
            'created_at': r['created_at'],
            'valid_from': r['valid_from'],
            'valid_until': r['valid_until'],
          },
        )
        .toList();
  }

  @override
  Future<Fact?> factById(String id) async {
    final rows = db.select(
      '''SELECT id, text, kind, importance, provenance, confidence,
                ttl_days, state, owner_key, created_at, valid_from, valid_until
         FROM facts WHERE id = ? LIMIT 1''',
      [id],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return Fact(
      id: r['id'] as String,
      text: r['text'] as String,
      kind: r['kind'] as String? ?? 'fact',
      importance: (r['importance'] as num?)?.toDouble() ?? 0.5,
      provenance: Fact.provenanceFromName(r['provenance']),
      confidence: (r['confidence'] as num?)?.toDouble() ?? 0.7,
      ttlDays: r['ttl_days'] as int?,
      state: r['state'] as String? ?? 'active',
      ownerKey: r['owner_key'] as String?,
      createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '')?.toUtc(),
      validFrom: DateTime.tryParse(r['valid_from']?.toString() ?? '')?.toUtc(),
      validUntil: DateTime.tryParse(
        r['valid_until']?.toString() ?? '',
      )?.toUtc(),
    );
  }

  @override
  Future<bool> reviewFact(
    String id, {
    required String state,
    Provenance? provenance,
  }) async {
    final existing = await factById(id);
    if (existing == null) return false;
    final reviewed = factWithReview(
      existing,
      state: state,
      provenance: provenance,
    );
    db.execute(
      'UPDATE facts SET state = ?, provenance = ? WHERE id = ?',
      [reviewed.state, reviewed.provenance.name, id],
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
    final existing = await factById(id);
    if (existing == null) return false;
    validateMemoryFactText(text);
    final currentOwner = existing.ownerKey?.trim();
    final requestedOwner = ownerKey?.trim();
    if (currentOwner == null || currentOwner.isEmpty) {
      if (requestedOwner == null || requestedOwner.isEmpty) return false;
    } else if (requestedOwner != null && requestedOwner != currentOwner) {
      return false;
    }
    final effectiveOwner = currentOwner == null || currentOwner.isEmpty
        ? requestedOwner
        : currentOwner;
    final confidence = existing.confidence.clamp(0.0, 0.3).toDouble();
    final rows = db.select(
      'SELECT rowid, text FROM facts WHERE id = ? LIMIT 1',
      [id],
    );
    db.execute(
      '''UPDATE facts
         SET text = ?, kind = ?, importance = ?, owner_key = ?, state = 'pending', provenance = 'agent', confidence = ?
         WHERE id = ?''',
      [
        text,
        kind ?? existing.kind,
        importance ?? existing.importance,
        effectiveOwner,
        confidence,
        id,
      ],
    );
    if (!_ftsTriggersActive && rows.isNotEmpty) {
      try {
        db.execute(
          "INSERT INTO facts_fts(facts_fts, rowid, text) VALUES('delete', ?, ?)",
          [rows.first['rowid'], rows.first['text']],
        );
        db.execute(
          'INSERT INTO facts_fts(rowid, text) SELECT rowid, text FROM facts WHERE id = ?',
          [id],
        );
      } catch (_) {
        // best-effort: facts remains authoritative when FTS5 is unavailable.
      }
    }
    final index = vectorIndex;
    if (index is VectorIndexRemover) {
      await (index as VectorIndexRemover).remove(id);
    }
    try {
      db.execute('DELETE FROM embeddings WHERE id = ?', [id]);
    } catch (_) {
      // best-effort: older databases may not have an embeddings table.
    }
    if (vectorIndex != null && embedder != null) {
      final vector = await embedder!(text);
      if (vector.isNotEmpty) {
        final meta = <String, Object?>{
          'text': text,
          'owner_key': effectiveOwner,
        };
        await vectorIndex!.upsert(id, vector, meta);
        _persistEmbedding(id, vector, meta);
      }
    }
    return true;
  }

  @override
  Future<bool> deleteFact(String id) async {
    final rows = db.select(
      'SELECT rowid, text FROM facts WHERE id = ? LIMIT 1',
      [id],
    );
    if (rows.isEmpty) return false;
    // facts_fts is an external-content table. Dengan trigger sinkronisasi
    // aktif indeks terurus otomatis; tanpa trigger (FTS5 minimal), baris
    // indeksnya dihapus eksplisit sebelum baris sumber.
    if (!_ftsTriggersActive) {
      try {
        db.execute(
          "INSERT INTO facts_fts(facts_fts, rowid, text) VALUES('delete', ?, ?)",
          [rows.first['rowid'], rows.first['text']],
        );
      } catch (_) {
        // FTS5 may be unavailable on a minimal SQLite build; the facts row is
        // still authoritative and will no longer be returned by safe retrieval.
      }
    }
    db.execute('DELETE FROM facts WHERE id = ?', [id]);
    // Embedding yang dibiarkan akan membangkitkan fakta terhapus: index
    // vektor durabel membaca tabel embeddings langsung (rag_query pada db
    // yang sama) dan _warmupVectorIndex memuatnya ulang saat restart. Hapus
    // dari tabel dan dari index aktif bila index mendukung penghapusan.
    try {
      db.execute('DELETE FROM embeddings WHERE id = ?', [id]);
    } catch (_) {
      // best-effort: tabel embeddings mungkin belum ada di db lama
    }
    final index = vectorIndex;
    if (index is VectorIndexRemover) {
      await (index as VectorIndexRemover).remove(id);
    }
    return true;
  }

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

  void close() => db.dispose();

  static String _escapeLike(String s) =>
      s.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
}
