import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:uuid/uuid.dart';

/// Cloud memory adapters (Hermes-style memory providers for hosted
/// services). Both speak [MemoryProvider] so [MemoryProviderRouter] fans
/// writes out and merges reads exactly like self-hosted REST backends.
///
const _uuid = Uuid();

/// Parsing is deliberately tolerant: hosted APIs evolve, so response
/// shapes are accepted as bare lists or wrapped maps and text is read
/// from the first of `memory`, `text`, or `content`. Failures surface as
/// exceptions; the router degrades retrieval instead of crashing.

/// [Mem0](https://mem0.ai) hosted or self-hosted (OSS) memory.
///
/// - upsert  → `POST {base}/v1/memories/` with
///   `{"messages": [{"role": "user", "content": ...}], "user_id": ...}`
/// - search  → `POST {base}/v2/memories/search/` with
///   `{"query": ..., "top_k": k, "filters": {"user_id": ...}}`
/// - forget  → `DELETE {base}/v1/memories/{id}/`
///
/// [apiKey] kosong (mis. deployment OSS self-hosted tanpa auth) → header
/// Authorization tidak dikirim sama sekali, bukan dikirim kosong.
class Mem0MemoryProvider implements MemoryProvider {
  Mem0MemoryProvider({
    required String apiKey,
    this.userId,
    String baseUrl = 'https://api.mem0.ai',
    HttpClient? client,
    this.timeout = const Duration(seconds: 10),
  }) : name = 'mem0',
       _base = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl,
       _apiKey = apiKey,
       _client = client ?? HttpClient();

  @override
  final String name;

  /// Default user scope when a record carries no [MemoryRecord.ownerKey].
  final String? userId;
  final String _base;
  final String _apiKey;
  final HttpClient _client;
  final Duration timeout;

  String _scope(String? ownerKey) => ownerKey ?? userId ?? 'tiko-agent';

  @override
  Future<void> upsert(MemoryRecord record) async {
    final req = await _client.postUrl(Uri.parse('$_base/v1/memories/'))
      ..headers.contentType = ContentType.json;
    if (_apiKey.isNotEmpty) {
      req.headers.set('Authorization', 'Token $_apiKey');
    }
    req.write(
      jsonEncode({
        'messages': [
          {'role': 'user', 'content': record.text},
        ],
        'user_id': _scope(record.ownerKey),
        if (record.tags.isNotEmpty) 'metadata': {'tags': record.tags},
      }),
    );
    final res = await req.close().timeout(timeout);
    await res.drain<void>();
    if (res.statusCode >= 400) {
      throw HttpException('mem0 upsert failed: HTTP ${res.statusCode}');
    }
  }

  @override
  Future<List<MemoryRecord>> search(
    String query, {
    int k = 8,
    String? ownerKey,
  }) async {
    final req = await _client.postUrl(Uri.parse('$_base/v2/memories/search/'))
      ..headers.contentType = ContentType.json;
    if (_apiKey.isNotEmpty) {
      req.headers.set('Authorization', 'Token $_apiKey');
    }
    req.write(
      jsonEncode({
        'query': query,
        'top_k': k,
        'filters': {'user_id': _scope(ownerKey)},
      }),
    );
    final res = await req.close().timeout(timeout);
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 400) {
      throw HttpException('mem0 search failed: HTTP ${res.statusCode}');
    }
    return parseCloudHits(jsonDecode(body), k);
  }

  @override
  Future<void> forget(String id) async {
    final req = await _client.deleteUrl(Uri.parse('$_base/v1/memories/$id/'));
    if (_apiKey.isNotEmpty) {
      req.headers.set('Authorization', 'Token $_apiKey');
    }
    final res = await req.close().timeout(timeout);
    await res.drain<void>();
    if (res.statusCode >= 400) {
      throw HttpException('mem0 forget failed: HTTP ${res.statusCode}');
    }
  }

  Future<void> close() async => _client.close(force: true);
}

/// Shared tolerant hit parsing for cloud adapters: accepts a bare list or
/// a wrapped map (`results`/`memories`/`records`) and reads text from the
/// first of `memory`, `text`, `content`.
List<MemoryRecord> parseCloudHits(dynamic json, int k, {String? ownerKey}) {
  List<dynamic> items;
  if (json is List) {
    items = json;
  } else if (json is Map) {
    items = [
      for (final key in const [
        'results',
        'memories',
        'records',
        'data',
        'matches',
      ])
        if (json[key] is List) ...(json[key] as List),
    ];
  } else {
    items = const [];
  }
  final out = <MemoryRecord>[];
  for (final raw in items.take(k)) {
    if (raw is! Map) continue;
    final text = [
      raw['memory'],
      raw['text'],
      raw['content'],
    ].whereType<String>().firstWhere((s) => s.isNotEmpty, orElse: () => '');
    if (text.isEmpty) continue;
    out.add(
      MemoryRecord(
        id: raw['id']?.toString() ?? '',
        text: text,
        score:
            (raw['score'] as num?)?.toDouble() ??
            (raw['similarity'] as num?)?.toDouble() ??
            0.0,
        ownerKey: ownerKey,
        tags: [
          for (final t in (raw['categories'] as List? ?? const []))
            if (t is String) t,
        ],
      ),
    );
  }
  return out;
}

/// [Honcho](https://honcho.dev) pluggable memory (self-hosted or cloud).
///
/// - upsert  → `POST {base}/v1/sessions/{sessionId}/memories` with
///   `{"messages": [{"role": "user", "content": ...}]}`
/// - search  → `POST {base}/v1/sessions/{sessionId}/search` with
///   `{"query": ..., "limit": k}`
/// - forget  → `DELETE {base}/v1/memories/{id}` (best-effort)
class HonchoMemoryProvider implements MemoryProvider {
  HonchoMemoryProvider({
    required String apiKey,
    required this.sessionId,
    String baseUrl = 'https://api.honcho.dev',
    HttpClient? client,
    this.timeout = const Duration(seconds: 10),
  }) : name = 'honcho',
       _base = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl,
       _apiKey = apiKey,
       _client = client ?? HttpClient();

  @override
  final String name;

  /// Honcho session the memories belong to.
  final String sessionId;
  final String _base;
  final String _apiKey;
  final HttpClient _client;
  final Duration timeout;

  @override
  Future<void> upsert(MemoryRecord record) async {
    final req =
        await _client.postUrl(
            Uri.parse('$_base/v1/sessions/$sessionId/memories'),
          )
          ..headers.contentType = ContentType.json
          ..headers.set('Authorization', 'Bearer $_apiKey')
          ..write(
            jsonEncode({
              'messages': [
                {'role': 'user', 'content': record.text},
              ],
            }),
          );
    final res = await req.close().timeout(timeout);
    await res.drain<void>();
    if (res.statusCode >= 400) {
      throw HttpException('honcho upsert failed: HTTP ${res.statusCode}');
    }
  }

  @override
  Future<List<MemoryRecord>> search(
    String query, {
    int k = 8,
    String? ownerKey,
  }) async {
    final req =
        await _client.postUrl(Uri.parse('$_base/v1/sessions/$sessionId/search'))
          ..headers.contentType = ContentType.json
          ..headers.set('Authorization', 'Bearer $_apiKey')
          ..write(jsonEncode({'query': query, 'limit': k}));
    final res = await req.close().timeout(timeout);
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 400) {
      throw HttpException('honcho search failed: HTTP ${res.statusCode}');
    }
    return parseCloudHits(jsonDecode(body), k, ownerKey: ownerKey);
  }

  @override
  Future<void> forget(String id) async {
    final req = await _client.deleteUrl(Uri.parse('$_base/v1/memories/$id'))
      ..headers.set('Authorization', 'Bearer $_apiKey');
    final res = await req.close().timeout(timeout);
    await res.drain<void>();
    if (res.statusCode >= 400) {
      throw HttpException('honcho forget failed: HTTP ${res.statusCode}');
    }
  }

  Future<void> close() async => _client.close(force: true);
}

/// [Supermemory](https://supermemory.ai) hosted memory.
///
/// - upsert  → `POST {base}/v3/documents` with `{"content": ..., "metadata":
///   {"user_id": ...}}`
/// - search  → `POST {base}/v3/search` with `{"q": ..., "limit": k}`;
///   hits are read from `matches` (tolerant parser also accepts other shapes)
/// - forget  → `DELETE {base}/v3/documents/{id}` (404 treated as success)
class SupermemoryMemoryProvider implements MemoryProvider {
  SupermemoryMemoryProvider({
    required String apiKey,
    this.userId,
    String baseUrl = 'https://api.supermemory.ai',
    HttpClient? client,
    this.timeout = const Duration(seconds: 10),
  }) : name = 'supermemory',
       _base = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl,
       _apiKey = apiKey,
       _client = client ?? HttpClient();

  @override
  final String name;

  /// Default user scope when a record carries no [MemoryRecord.ownerKey].
  final String? userId;
  final String _base;
  final String _apiKey;
  final HttpClient _client;
  final Duration timeout;

  String _scope(String? ownerKey) => ownerKey ?? userId ?? 'tiko-agent';

  @override
  Future<void> upsert(MemoryRecord record) async {
    final req = await _client.postUrl(Uri.parse('$_base/v3/documents'))
      ..headers.contentType = ContentType.json
      ..headers.set('Authorization', 'Bearer $_apiKey')
      ..write(
        jsonEncode({
          'content': record.text,
          'metadata': {
            'user_id': _scope(record.ownerKey),
            if (record.tags.isNotEmpty) 'tags': record.tags,
          },
        }),
      );
    final res = await req.close().timeout(timeout);
    await res.drain<void>();
    if (res.statusCode >= 400) {
      throw HttpException('supermemory upsert failed: HTTP ${res.statusCode}');
    }
  }

  @override
  Future<List<MemoryRecord>> search(
    String query, {
    int k = 8,
    String? ownerKey,
  }) async {
    final req = await _client.postUrl(Uri.parse('$_base/v3/search'))
      ..headers.contentType = ContentType.json
      ..headers.set('Authorization', 'Bearer $_apiKey')
      ..write(jsonEncode({'q': query, 'limit': k}));
    final res = await req.close().timeout(timeout);
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 400) {
      throw HttpException('supermemory search failed: HTTP ${res.statusCode}');
    }
    return parseCloudHits(jsonDecode(body), k, ownerKey: ownerKey);
  }

  @override
  Future<void> forget(String id) async {
    final req = await _client.deleteUrl(Uri.parse('$_base/v3/documents/$id'))
      ..headers.set('Authorization', 'Bearer $_apiKey');
    final res = await req.close().timeout(timeout);
    await res.drain<void>();
    if (res.statusCode >= 400 && res.statusCode != 404) {
      throw HttpException('supermemory forget failed: HTTP ${res.statusCode}');
    }
  }

  Future<void> close() async => _client.close(force: true);
}

/// [Hindsight](https://github.com/vectra-dev/hindsight) memory service
/// (self-hosted or cloud).
///
/// - upsert  → `POST {base}/v1/memories` with
///   `{"text": ..., "user_id": ...}`
/// - search  → `POST {base}/v1/memories/search` with
///   `{"query": ..., "limit": k}`
/// - forget  → `DELETE {base}/v1/memories/{id}` (404 treated as success)
class HindsightMemoryProvider implements MemoryProvider {
  HindsightMemoryProvider({
    required String apiKey,
    this.userId,
    String baseUrl = 'http://localhost:8000',
    HttpClient? client,
    this.timeout = const Duration(seconds: 10),
  }) : name = 'hindsight',
       _base = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl,
       _apiKey = apiKey,
       _client = client ?? HttpClient();

  @override
  final String name;

  /// Default user scope when a record carries no [MemoryRecord.ownerKey].
  final String? userId;
  final String _base;
  final String _apiKey;
  final HttpClient _client;
  final Duration timeout;

  String _scope(String? ownerKey) => ownerKey ?? userId ?? 'tiko-agent';

  @override
  Future<void> upsert(MemoryRecord record) async {
    final req = await _client.postUrl(Uri.parse('$_base/v1/memories'))
      ..headers.contentType = ContentType.json
      ..headers.set('Authorization', 'Bearer $_apiKey')
      ..write(
        jsonEncode({'text': record.text, 'user_id': _scope(record.ownerKey)}),
      );
    final res = await req.close().timeout(timeout);
    await res.drain<void>();
    if (res.statusCode >= 400) {
      throw HttpException('hindsight upsert failed: HTTP ${res.statusCode}');
    }
  }

  @override
  Future<List<MemoryRecord>> search(
    String query, {
    int k = 8,
    String? ownerKey,
  }) async {
    final req = await _client.postUrl(Uri.parse('$_base/v1/memories/search'))
      ..headers.contentType = ContentType.json
      ..headers.set('Authorization', 'Bearer $_apiKey')
      ..write(jsonEncode({'query': query, 'limit': k}));
    final res = await req.close().timeout(timeout);
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 400) {
      throw HttpException('hindsight search failed: HTTP ${res.statusCode}');
    }
    return parseCloudHits(jsonDecode(body), k, ownerKey: ownerKey);
  }

  @override
  Future<void> forget(String id) async {
    final req = await _client.deleteUrl(Uri.parse('$_base/v1/memories/$id'))
      ..headers.set('Authorization', 'Bearer $_apiKey');
    final res = await req.close().timeout(timeout);
    await res.drain<void>();
    if (res.statusCode >= 400 && res.statusCode != 404) {
      throw HttpException('hindsight forget failed: HTTP ${res.statusCode}');
    }
  }

  Future<void> close() async => _client.close(force: true);
}

/// [Chroma](https://trychroma.com) self-hosted collection memory (REST v2).
///
/// Text-based: dokumen dikirim apa adanya (`documents`), embedding
/// dikerjakan server Chroma — cocok dipakai tanpa embedder lokal.
///
/// - resolve → `GET {base}/api/v2/tenants/{tenant}/databases/{db}/
///   collections/{collection}` → id koleksi (di-cache per instance)
/// - upsert  → `POST .../collections/{id}/add`
///   `{\"ids\": [...], \"documents\": [...]}`
/// - search  → `POST .../collections/{id}/query`
///   `{\"query_texts\": [q], \"n_results\": k}` →
///   `{\"documents\": [[...]], \"distances\": [[...]], \"ids\": [[...]]}`
/// - forget  → `POST .../collections/{id}/delete` `{\"ids\": [id]}`
///
/// Parsing toleran terhadap respons tanpa `distances`/`ids`. Kegagalan
/// (koleksi tidak ditemukan, HTTP >= 400) melempar exception — router
/// memperlakukan sebagai retrieval terdegradasi, bukan fatal. Resolusi id
/// koleksi di-cache; operator yang menghapus-buat ulang koleksi dengan nama
/// sama perlu restart runtime (dicatat jujur, bukan disembunyikan).
class ChromaMemoryProvider implements MemoryProvider {
  ChromaMemoryProvider({
    required String baseUrl,
    required this.collection,
    this.tenant = 'default_tenant',
    this.database = 'default_database',
    this.apiKey = '',
    HttpClient? client,
    this.timeout = const Duration(seconds: 10),
  }) : name = 'chroma:$collection',
       _base = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl,
       _client = client ?? HttpClient();

  @override
  final String name;

  /// Nama koleksi target (wajib — fail-closed bila kosong).
  final String collection;
  final String tenant;
  final String database;
  final String apiKey;
  final String _base;
  final HttpClient _client;
  final Duration timeout;

  String? _collectionId;

  String get _collectionsBase =>
      '$_base/api/v2/tenants/$tenant/databases/$database/collections';

  void _auth(HttpClientRequest req) {
    if (apiKey.isNotEmpty) {
      req.headers.set('Authorization', 'Bearer $apiKey');
    }
  }

  /// Resolve id koleksi dari nama (sekali per instance); gagal → exception
  /// jujur, tanpa fallback diam-diam.
  Future<String> _resolveCollectionId() async {
    final cached = _collectionId;
    if (cached != null) return cached;
    final req = await _client
        .getUrl(Uri.parse('$_collectionsBase/$collection'))
        .timeout(timeout);
    _auth(req);
    final res = await req.close().timeout(timeout);
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 400) {
      throw HttpException(
        'chroma collection resolve failed: HTTP ${res.statusCode}',
      );
    }
    final decoded = jsonDecode(body);
    final id = decoded is Map ? decoded['id']?.toString() : null;
    if (id == null || id.isEmpty) {
      throw const HttpException(
        'chroma collection resolve: id tidak ditemukan',
      );
    }
    _collectionId = id;
    return id;
  }

  @override
  Future<void> upsert(MemoryRecord record) async {
    final id = await _resolveCollectionId();
    final docId = record.id.isNotEmpty ? record.id : _uuid.v4();
    final req = await _client
        .postUrl(Uri.parse('$_collectionsBase/$id/add'))
        .timeout(timeout);
    _auth(req);
    req.headers.contentType = ContentType.json;
    req.write(
      jsonEncode({
        'ids': [docId],
        'documents': [record.text],
        if (record.tags.isNotEmpty)
          'metadatas': [
            {'tags': record.tags},
          ],
      }),
    );
    final res = await req.close().timeout(timeout);
    await res.drain<void>();
    if (res.statusCode >= 400) {
      throw HttpException('chroma add failed: HTTP ${res.statusCode}');
    }
  }

  @override
  Future<List<MemoryRecord>> search(
    String query, {
    int k = 8,
    String? ownerKey,
  }) async {
    final id = await _resolveCollectionId();
    final req = await _client
        .postUrl(Uri.parse('$_collectionsBase/$id/query'))
        .timeout(timeout);
    _auth(req);
    req.headers.contentType = ContentType.json;
    req.write(
      jsonEncode({
        'query_texts': [query],
        'n_results': k,
      }),
    );
    final res = await req.close().timeout(timeout);
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 400) {
      throw HttpException('chroma query failed: HTTP ${res.statusCode}');
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map) return const [];
    final documents = decoded['documents'];
    final distances = decoded['distances'];
    final ids = decoded['ids'];
    if (documents is! List || documents.isEmpty) return const [];
    final firstDocs = documents.first;
    if (firstDocs is! List) return const [];
    List? firstDist;
    if (distances is List && distances.isNotEmpty && distances.first is List) {
      firstDist = distances.first as List;
    }
    List? firstIds;
    if (ids is List && ids.isNotEmpty && ids.first is List) {
      firstIds = ids.first as List;
    }
    final out = <MemoryRecord>[];
    for (var i = 0; i < firstDocs.length && out.length < k; i++) {
      final text = firstDocs[i];
      if (text is! String || text.isEmpty) continue;
      final dist = firstDist != null && i < firstDist.length
          ? (firstDist[i] as num?)?.toDouble()
          : null;
      out.add(
        MemoryRecord(
          id: firstIds != null && i < firstIds.length
              ? (firstIds[i]?.toString() ?? '')
              : '',
          text: text,
          // Jarak kosinus Chroma: kecil = mirip. Konversi jujur ke skor
          // kesamaan 0..1; tanpa jarak → 0.0 (tidak mengklaim skor).
          score: dist == null ? 0.0 : (1.0 - dist).clamp(0.0, 1.0),
          ownerKey: ownerKey,
        ),
      );
    }
    return out;
  }

  @override
  Future<void> forget(String id) async {
    final cid = await _resolveCollectionId();
    final req = await _client
        .postUrl(Uri.parse('$_collectionsBase/$cid/delete'))
        .timeout(timeout);
    _auth(req);
    req.headers.contentType = ContentType.json;
    req.write(
      jsonEncode({
        'ids': [id],
      }),
    );
    final res = await req.close().timeout(timeout);
    await res.drain<void>();
    if (res.statusCode >= 400) {
      throw HttpException('chroma delete failed: HTTP ${res.statusCode}');
    }
  }

  Future<void> close() async => _client.close(force: true);
}

/// Klien REST Qdrant self-hosted (docs/90 §4 prioritas #6, docs/96):
/// vector database dengan embedding eksplisit — berbeda dari Chroma yang
/// menerima teks mentah, Qdrant butuh vektor sehingga [embed] wajib.
///
/// Kontrak fail-closed:
/// - Embed kosong/gagal → [HttpException] (tidak menyimpan tanpa vektor,
///   tidak fallback diam-diam ke lexical).
/// - HTTP ≥ 400 → [HttpException] dengan pesan jujur.
/// - Auth Bearer opsional — [apiKey] kosong → header tidak dikirim.
///
/// Pemetaan id: Qdrant hanya menerima point id UUID/u64, sedangkan
/// [MemoryRecord.id] bebas bentuk — id asli disimpan di payload
/// `record_id`, point id selalu UUID baru. [forget] menghapus via filter
/// payload `record_id`.
///
/// Collection dibuat otomatis (PUT) bila belum ada, dengan dimensi vektor
/// dari embed pertama; keberadaan di-cache per instance — collection yang
/// dihapus lalu dibuat ulang dengan dimensi lain perlu restart runtime
/// (dijelaskan jujur, sama seperti batasan cache Chroma).
class QdrantMemoryProvider implements MemoryProvider {
  QdrantMemoryProvider({
    required String baseUrl,
    required this.collection,
    required Future<List<double>> Function(String text) embed,
    this.apiKey = '',
    HttpClient? client,
    this.timeout = const Duration(seconds: 15),
  }) : _embed = embed,
       name = 'qdrant:$collection',
       _base = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl,
       _client = client ?? HttpClient();

  @override
  final String name;

  /// Nama collection Qdrant target (wajib — fail-closed bila kosong).
  final String collection;
  final String apiKey;
  final String _base;
  final HttpClient _client;
  final Duration timeout;
  final Future<List<double>> Function(String text) _embed;

  bool? _collectionReady;

  void _auth(HttpClientRequest req) {
    if (apiKey.isNotEmpty) {
      req.headers.set('Authorization', 'Bearer $apiKey');
    }
  }

  Future<Map<String, dynamic>?> _getJson(Uri uri) async {
    final req = await _client.getUrl(uri).timeout(timeout);
    _auth(req);
    final res = await req.close().timeout(timeout);
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode == 404) return null;
    if (res.statusCode >= 400) {
      throw HttpException('qdrant GET gagal: HTTP ${res.statusCode}');
    }
    return jsonDecode(body) as Map<String, dynamic>;
  }

  /// Pastikan collection ada (sekali per instance): 404 → buat dengan
  /// dimensi [dim]; error lain → exception jujur.
  Future<void> _ensureCollection(int dim) async {
    final ready = _collectionReady;
    if (ready == true) return;
    final existing = await _getJson(
      Uri.parse('$_base/collections/$collection'),
    );
    if (existing == null) {
      final req = await _client.putUrl(
        Uri.parse('$_base/collections/$collection'),
      );
      _auth(req);
      req.headers.contentType = ContentType.json;
      req.write(
        jsonEncode({
          'vectors': {'size': dim, 'distance': 'Cosine'},
        }),
      );
      final res = await req.close().timeout(timeout);
      await res.drain<void>();
      if (res.statusCode >= 400) {
        throw HttpException(
          'qdrant buat collection gagal: HTTP ${res.statusCode}',
        );
      }
    }
    _collectionReady = true;
  }

  Future<List<double>> _embedOrThrow(String text) async {
    final vector = await _embed(text);
    if (vector.isEmpty) {
      throw HttpException(
        'qdrant embed kosong untuk teks (${text.length} char) — '
        'menolak simpan/cari tanpa vektor (fail-closed)',
      );
    }
    return vector;
  }

  @override
  Future<void> upsert(MemoryRecord record) async {
    final vector = await _embedOrThrow(record.text);
    await _ensureCollection(vector.length);
    final req = await _client
        .postUrl(Uri.parse('$_base/collections/$collection/points?wait=true'))
        .timeout(timeout);
    _auth(req);
    req.headers.contentType = ContentType.json;
    req.write(
      jsonEncode({
        'points': [
          {
            'id': _uuid.v4(),
            'vector': vector,
            'payload': {
              'record_id': record.id,
              'text': record.text,
              'owner_key': record.ownerKey,
              if (record.tags.isNotEmpty) 'tags': record.tags,
            },
          },
        ],
      }),
    );
    final res = await req.close().timeout(timeout);
    await res.drain<void>();
    if (res.statusCode >= 400) {
      throw HttpException('qdrant upsert gagal: HTTP ${res.statusCode}');
    }
  }

  @override
  Future<List<MemoryRecord>> search(
    String query, {
    int k = 8,
    String? ownerKey,
  }) async {
    final vector = await _embedOrThrow(query);
    await _ensureCollection(vector.length);
    final req = await _client
        .postUrl(Uri.parse('$_base/collections/$collection/points/query'))
        .timeout(timeout);
    _auth(req);
    req.headers.contentType = ContentType.json;
    req.write(
      jsonEncode({
        'query': vector,
        'limit': k,
        'with_payload': true,
        if (ownerKey != null)
          'filter': {
            'must': [
              {
                'key': 'owner_key',
                'match': {'value': ownerKey},
              },
            ],
          },
      }),
    );
    final res = await req.close().timeout(timeout);
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 400) {
      throw HttpException('qdrant query gagal: HTTP ${res.statusCode}');
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map) return const [];
    final result = decoded['result'];
    final points = result is Map ? result['points'] : null;
    if (points is! List) return const [];
    final out = <MemoryRecord>[];
    for (final p in points) {
      if (p is! Map) continue;
      final payload = p['payload'];
      if (payload is! Map) continue;
      final text = payload['text'];
      if (text is! String || text.isEmpty) continue;
      final score = (p['score'] as num?)?.toDouble();
      out.add(
        MemoryRecord(
          // id asli dari payload record_id; tanpa itu kosong (jujur).
          id: payload['record_id']?.toString() ?? '',
          text: text,
          // Skor Qdrant Cosine sudah berupa similarity; clamp 0..1 jujur.
          score: score == null ? 0.0 : score.clamp(0.0, 1.0),
          ownerKey: payload['owner_key']?.toString(),
          tags: payload['tags'] is List
              ? [for (final t in payload['tags'] as List) t.toString()]
              : const [],
        ),
      );
      if (out.length >= k) break;
    }
    return out;
  }

  @override
  Future<void> forget(String id) async {
    // Jangan buat collection sebagai efek samping penghapusan: bila
    // collection belum ada, memanggil _ensureCollection akan membuatnya
    // dengan dimensi vektor palsu (1) dan upsert berikutnya dengan dimensi
    // asli gagal 400. Collection absen → tidak ada yang bisa dihapus.
    final existing = await _getJson(
      Uri.parse('$_base/collections/$collection'),
    );
    if (existing == null) return;
    final req = await _client
        .postUrl(Uri.parse('$_base/collections/$collection/points/delete'))
        .timeout(timeout);
    _auth(req);
    req.headers.contentType = ContentType.json;
    req.write(
      jsonEncode({
        'filter': {
          'must': [
            {
              'key': 'record_id',
              'match': {'value': id},
            },
          ],
        },
      }),
    );
    final res = await req.close().timeout(timeout);
    await res.drain<void>();
    if (res.statusCode >= 400) {
      throw HttpException('qdrant delete gagal: HTTP ${res.statusCode}');
    }
  }

  Future<void> close() async => _client.close(force: true);
}
