import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  late HttpServer server;
  late String base;
  final mem0Store = <String, Map<String, dynamic>>{};
  final honchoStore = <String, Map<String, dynamic>>{};
  final supermemoryStore = <String, Map<String, dynamic>>{};
  final hindsightStore = <String, Map<String, dynamic>>{};
  final chromaStore = <String, String>{};
  final qdrantStore = <String, Map<String, dynamic>>{};
  var qdrantCollectionExists = false;
  String? lastQdrantAuth;
  String? lastMem0Auth;
  String? lastChromaAuth;

  setUp(() async {
    mem0Store.clear();
    honchoStore.clear();
    supermemoryStore.clear();
    hindsightStore.clear();
    chromaStore.clear();
    qdrantStore.clear();
    qdrantCollectionExists = false;
    lastMem0Auth = null;
    lastChromaAuth = null;
    lastQdrantAuth = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final body = await utf8.decodeStream(req);
      req.response.headers.contentType = ContentType.json;
      if (req.uri.path == '/v1/memories/' && req.method == 'POST') {
        lastMem0Auth = req.headers.value('authorization');
        final json = jsonDecode(body) as Map<String, dynamic>;
        final messages = json['messages'] as List;
        final content = (messages.first as Map)['content'] as String;
        final id = 'm${mem0Store.length}';
        mem0Store[id] = {
          'id': id,
          'memory': content,
          'score': 0.9,
          'categories': ['migrated'],
        };
        await req.response.close();
        return;
      }
      if (req.uri.path == '/v2/memories/search/' && req.method == 'POST') {
        lastMem0Auth = req.headers.value('authorization');
        final json = jsonDecode(body) as Map<String, dynamic>;
        final filters = json['filters'] as Map<String, dynamic>? ?? {};
        final query = (json['query'] as String? ?? '').toLowerCase();
        final userId = filters['user_id'] as String?;
        final hits = [
          for (final e in mem0Store.entries)
            if ((e.value['memory'] as String).toLowerCase().contains(query))
              {...e.value, 'user_id': userId},
        ].toList();
        req.response.write(jsonEncode(hits));
        await req.response.close();
        return;
      }
      if (req.uri.path.startsWith('/v1/memories/') &&
          req.uri.path.endsWith('/') &&
          req.method == 'DELETE') {
        final id = req.uri.pathSegments[2];
        mem0Store.remove(id);
        await req.response.close();
        return;
      }
      if (req.uri.path == '/v1/sessions/s1/memories' && req.method == 'POST') {
        final json = jsonDecode(body) as Map<String, dynamic>;
        final messages = json['messages'] as List;
        final content = (messages.first as Map)['content'] as String;
        final id = 'h${honchoStore.length}';
        honchoStore[id] = {'id': id, 'content': content};
        await req.response.close();
        return;
      }
      if (req.uri.path == '/v1/sessions/s1/search' && req.method == 'POST') {
        final json = jsonDecode(body) as Map<String, dynamic>;
        final query = (json['query'] as String? ?? '').toLowerCase();
        final hits = [
          for (final e in honchoStore.entries)
            if ((e.value['content'] as String).toLowerCase().contains(query))
              e.value,
        ].toList();
        req.response.write(jsonEncode({'memories': hits}));
        await req.response.close();
        return;
      }
      if (req.uri.path == '/v3/documents' && req.method == 'POST') {
        final json = jsonDecode(body) as Map<String, dynamic>;
        final content = json['content'] as String;
        final id = 'sm${supermemoryStore.length}';
        supermemoryStore[id] = {'id': id, 'content': content, 'score': 0.88};
        req.response.write(jsonEncode({'id': id}));
        await req.response.close();
        return;
      }
      if (req.uri.path == '/v3/search' && req.method == 'POST') {
        final json = jsonDecode(body) as Map<String, dynamic>;
        final query = (json['q'] as String? ?? '').toLowerCase();
        final hits = [
          for (final e in supermemoryStore.entries)
            if ((e.value['content'] as String).toLowerCase().contains(query))
              e.value,
        ].toList();
        req.response.write(jsonEncode({'matches': hits}));
        await req.response.close();
        return;
      }
      if (req.uri.path.startsWith('/v3/documents/') && req.method == 'DELETE') {
        supermemoryStore.remove(req.uri.pathSegments.last);
        await req.response.close();
        return;
      }
      if (req.uri.path == '/v1/memories' && req.method == 'POST') {
        final json = jsonDecode(body) as Map<String, dynamic>;
        final text = json['text'] as String;
        final id = 'hs${hindsightStore.length}';
        hindsightStore[id] = {'id': id, 'text': text, 'similarity': 0.91};
        await req.response.close();
        return;
      }
      if (req.uri.path == '/v1/memories/search' && req.method == 'POST') {
        final json = jsonDecode(body) as Map<String, dynamic>;
        final query = (json['query'] as String? ?? '').toLowerCase();
        final hits = [
          for (final e in hindsightStore.entries)
            if ((e.value['text'] as String).toLowerCase().contains(query))
              e.value,
        ].toList();
        req.response.write(jsonEncode({'results': hits}));
        await req.response.close();
        return;
      }
      if (req.uri.path.startsWith('/v1/memories/') && req.method == 'DELETE') {
        hindsightStore.remove(req.uri.pathSegments.last);
        await req.response.close();
        return;
      }
      const chromaPrefix =
          '/api/v2/tenants/default_tenant/databases/default_database/collections';
      if (req.uri.path == '$chromaPrefix/notes' && req.method == 'GET') {
        lastChromaAuth = req.headers.value('authorization');
        req.response.write(jsonEncode({'id': 'col-1'}));
        await req.response.close();
        return;
      }
      if (req.uri.path == '$chromaPrefix/col-1/add' && req.method == 'POST') {
        final json = jsonDecode(body) as Map<String, dynamic>;
        final ids = json['ids'] as List;
        final docs = json['documents'] as List;
        for (var i = 0; i < ids.length; i++) {
          chromaStore[ids[i] as String] = docs[i] as String;
        }
        await req.response.close();
        return;
      }
      if (req.uri.path == '$chromaPrefix/col-1/query' && req.method == 'POST') {
        lastChromaAuth = req.headers.value('authorization');
        final json = jsonDecode(body) as Map<String, dynamic>;
        final query = ((json['query_texts'] as List?)?.first as String? ?? '')
            .toLowerCase();
        final n = json['n_results'] as int? ?? 8;
        final hits = [
          for (final e in chromaStore.entries)
            if (e.value.toLowerCase().contains(query)) e,
        ].take(n).toList();
        req.response.write(
          jsonEncode({
            'documents': [
              for (final e in hits) [e.value],
            ],
            'distances': [
              for (final _ in hits) [0.12],
            ],
            'ids': [
              for (final e in hits) [e.key],
            ],
          }),
        );
        await req.response.close();
        return;
      }
      if (req.uri.path == '$chromaPrefix/col-1/delete' &&
          req.method == 'POST') {
        final json = jsonDecode(body) as Map<String, dynamic>;
        for (final id in (json['ids'] as List)) {
          chromaStore.remove(id as String);
        }
        await req.response.close();
        return;
      }
      const qdrantPrefix = '/collections/vectors';
      if (req.uri.path == qdrantPrefix && req.method == 'GET') {
        lastQdrantAuth = req.headers.value('authorization');
        req.response.statusCode = qdrantCollectionExists ? 200 : 404;
        req.response.write(
          jsonEncode(
            qdrantCollectionExists
                ? {
                    'result': {'status': 'green'},
                  }
                : {'status': 'error'},
          ),
        );
        await req.response.close();
        return;
      }
      if (req.uri.path == qdrantPrefix && req.method == 'PUT') {
        qdrantCollectionExists = true;
        await req.response.close();
        return;
      }
      if (req.uri.path == '$qdrantPrefix/points' &&
          req.method == 'POST' &&
          req.uri.queryParameters['wait'] == 'true') {
        final json = jsonDecode(body) as Map<String, dynamic>;
        for (final p in (json['points'] as List)) {
          final point = p as Map<String, dynamic>;
          qdrantStore[point['id'] as String] =
              point['payload'] as Map<String, dynamic>;
        }
        req.response.write(
          jsonEncode({
            'result': {'status': 'completed'},
          }),
        );
        await req.response.close();
        return;
      }
      if (req.uri.path == '$qdrantPrefix/points/query' &&
          req.method == 'POST') {
        lastQdrantAuth = req.headers.value('authorization');
        final json = jsonDecode(body) as Map<String, dynamic>;
        final limit = json['limit'] as int? ?? 8;
        req.response.write(
          jsonEncode({
            'result': {
              'points': [
                for (final e in qdrantStore.entries.take(limit))
                  {'id': e.key, 'score': 0.87, 'payload': e.value},
              ],
            },
          }),
        );
        await req.response.close();
        return;
      }
      if (req.uri.path == '$qdrantPrefix/points/delete' &&
          req.method == 'POST') {
        final json = jsonDecode(body) as Map<String, dynamic>;
        final must = (json['filter'] as Map)['must'] as List;
        final target = ((must.first as Map)['match'] as Map)['value'] as String;
        qdrantStore.removeWhere((_, payload) => payload['record_id'] == target);
        req.response.write(
          jsonEncode({
            'result': {'status': 'completed'},
          }),
        );
        await req.response.close();
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  test('Mem0MemoryProvider upsert, search and forget round-trip', () async {
    final provider = Mem0MemoryProvider(
      apiKey: 'test-key',
      baseUrl: base,
      userId: 'user-1',
    );
    await provider.upsert(
      const MemoryRecord(
        id: 'r1',
        text: 'pengguna suka kopi manual brew',
        ownerKey: 'user-1',
      ),
    );
    expect(mem0Store, hasLength(1));

    final hits = await provider.search('kopi', k: 5);
    expect(hits, hasLength(1));
    expect(hits.first.text, 'pengguna suka kopi manual brew');
    expect(hits.first.tags, contains('migrated'));

    await provider.forget(hits.first.id);
    expect(mem0Store, isEmpty);
    await provider.close();
  });

  test('HonchoMemoryProvider upsert and search', () async {
    final provider = HonchoMemoryProvider(
      apiKey: 'test-key',
      sessionId: 's1',
      baseUrl: base,
    );
    await provider.upsert(
      const MemoryRecord(id: 'r2', text: 'deploy tiap jumat'),
    );
    final hits = await provider.search('deploy', k: 5);
    expect(hits, hasLength(1));
    expect(hits.first.text, 'deploy tiap jumat');
    await provider.close();
  });

  test('parseCloudHits tolerates wrapped and bare-list shapes', () {
    final fromMap = parseCloudHits({
      'results': [
        {'memory': 'halo', 'score': 0.5},
      ],
    }, 5);
    expect(fromMap.single.text, 'halo');
    final fromList = parseCloudHits([
      {'text': 'dunia'},
    ], 5);
    expect(fromList.single.text, 'dunia');
    expect(parseCloudHits({'other': []}, 5), isEmpty);
  });

  test(
    'SupermemoryMemoryProvider upsert, search and forget round-trip',
    () async {
      final provider = SupermemoryMemoryProvider(
        apiKey: 'test-key',
        baseUrl: base,
        userId: 'user-2',
      );
      await provider.upsert(
        const MemoryRecord(
          id: 'r3',
          text: 'rapat produk setiap senin',
          ownerKey: 'user-2',
        ),
      );
      expect(supermemoryStore, hasLength(1));

      final hits = await provider.search('rapat', k: 5);
      expect(hits, hasLength(1));
      expect(hits.first.text, 'rapat produk setiap senin');
      expect(hits.first.score, closeTo(0.88, 1e-9));

      await provider.forget(hits.first.id);
      expect(supermemoryStore, isEmpty);
      await provider.close();
    },
  );

  test(
    'HindsightMemoryProvider upsert, search and forget round-trip',
    () async {
      final provider = HindsightMemoryProvider(
        apiKey: 'test-key',
        baseUrl: base,
        userId: 'user-3',
      );
      await provider.upsert(
        const MemoryRecord(
          id: 'r4',
          text: 'server produksi di region asia',
          ownerKey: 'user-3',
        ),
      );
      expect(hindsightStore, hasLength(1));

      final hits = await provider.search('server', k: 5);
      expect(hits, hasLength(1));
      expect(hits.first.text, 'server produksi di region asia');
      expect(hits.first.score, closeTo(0.91, 1e-9));

      await provider.forget(hits.first.id);
      expect(hindsightStore, isEmpty);
      await provider.close();
    },
  );

  test(
    'Mem0MemoryProvider tanpa apiKey tidak mengirim Authorization',
    () async {
      final provider = Mem0MemoryProvider(
        apiKey: '',
        baseUrl: base,
        userId: 'user-1',
      );
      await provider.upsert(
        const MemoryRecord(id: 'r5', text: 'mem0 oss self-host tanpa auth'),
      );
      final hits = await provider.search('self-host', k: 5);
      expect(hits, hasLength(1));
      expect(lastMem0Auth, isNull);
      await provider.forget(hits.first.id);
      expect(mem0Store, isEmpty);
      await provider.close();
    },
  );

  test('ChromaMemoryProvider upsert, search and forget round-trip', () async {
    final provider = ChromaMemoryProvider(
      baseUrl: base,
      collection: 'notes',
      apiKey: 'test-key',
    );
    expect(provider.name, 'chroma:notes');
    await provider.upsert(
      const MemoryRecord(id: 'c1', text: 'catatan arsitektur tiko'),
    );
    expect(chromaStore, hasLength(1));
    expect(lastChromaAuth, 'Bearer test-key');

    final hits = await provider.search('arsitektur', k: 5);
    expect(hits, hasLength(1));
    expect(hits.first.id, 'c1');
    expect(hits.first.text, 'catatan arsitektur tiko');
    expect(hits.first.score, closeTo(0.88, 1e-9));

    await provider.forget(hits.first.id);
    expect(chromaStore, isEmpty);
    await provider.close();
  });

  test(
    'ChromaMemoryProvider tanpa apiKey dan id kosong memakai uuid',
    () async {
      final provider = ChromaMemoryProvider(baseUrl: base, collection: 'notes');
      await provider.upsert(
        const MemoryRecord(id: '', text: 'dokumen tanpa id'),
      );
      expect(chromaStore, hasLength(1));
      expect(chromaStore.keys.single, isNotEmpty);
      expect(lastChromaAuth, isNull);
      await provider.close();
    },
  );

  test(
    'ChromaMemoryProvider resolve gagal melempar HttpException (fail-closed)',
    () async {
      final provider = ChromaMemoryProvider(
        baseUrl: base,
        collection: 'tidak-ada',
      );
      await expectLater(
        provider.upsert(const MemoryRecord(id: 'c9', text: 'apa pun')),
        throwsA(isA<HttpException>()),
      );
      await provider.close();
    },
  );

  test(
    'QdrantMemoryProvider round-trip: 404 → buat collection → upsert/query/delete',
    () async {
      final provider = QdrantMemoryProvider(
        baseUrl: base,
        collection: 'vectors',
        embed: (text) async => [1.0, 0.5, text.length / 100],
        apiKey: 'test-key',
      );
      await provider.upsert(
        const MemoryRecord(
          id: 'r7',
          text: 'fakta vektor qdrant',
          ownerKey: 'user-9',
        ),
      );
      expect(
        qdrantCollectionExists,
        isTrue,
        reason: 'collection otomatis dibuat saat 404',
      );
      expect(lastQdrantAuth, 'Bearer test-key');
      expect(qdrantStore, hasLength(1));
      expect(qdrantStore.values.first['record_id'], 'r7');

      final hits = await provider.search('fakta vektor', k: 5);
      expect(hits, hasLength(1));
      expect(hits.first.id, 'r7');
      expect(hits.first.text, 'fakta vektor qdrant');
      expect(hits.first.score, closeTo(0.87, 1e-9));

      await provider.forget('r7');
      expect(qdrantStore, isEmpty);
      await provider.close();
    },
  );

  test('QdrantMemoryProvider embed kosong ditolak (fail-closed)', () async {
    final provider = QdrantMemoryProvider(
      baseUrl: base,
      collection: 'vectors',
      embed: (_) async => const [],
    );
    await expectLater(
      provider.upsert(const MemoryRecord(id: 'r8', text: 'apa pun')),
      throwsA(isA<HttpException>()),
    );
    await provider.close();
  });

  test(
    'Mem0MemoryProvider upsert mengirim Authorization saat apiKey ada',
    () async {
      final provider = Mem0MemoryProvider(
        apiKey: 'test-key',
        baseUrl: base,
        userId: 'user-1',
      );
      await provider.upsert(
        const MemoryRecord(id: 'r9', text: 'fakta auth mem0'),
      );
      expect(
        lastMem0Auth,
        'Token test-key',
        reason:
            'upsert wajib mengirim Authorization seperti search/forget, '
            'bukan diam-diam tanpa auth (401 di server asli)',
      );
      await provider.close();
    },
  );

  test(
    'QdrantMemoryProvider forget tidak membuat collection bila belum ada',
    () async {
      final provider = QdrantMemoryProvider(
        baseUrl: base,
        collection: 'vectors',
        embed: (text) async => [1.0, 0.5, text.length / 100],
        apiKey: 'test-key',
      );
      expect(qdrantCollectionExists, isFalse);
      await provider.forget('rid-tidak-ada');
      expect(
        qdrantCollectionExists,
        isFalse,
        reason:
            'forget tidak boleh membuat collection dengan dimensi '
            'vektor palsu — upsert berikutnya dengan dimensi asli gagal 400',
      );
      await provider.close();
    },
  );
}
