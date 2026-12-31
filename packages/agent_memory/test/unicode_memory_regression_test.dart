import 'dart:ffi';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';
import 'package:sqlite3/open.dart';
import 'package:test/test.dart';

Fact _fact(String id, String text, {String? ownerKey = 'user-1'}) => Fact(
      id: id,
      text: text,
      ownerKey: ownerKey,
      provenance: Provenance.user,
      state: 'active',
    );

void main() {
  setUpAll(() {
    open.overrideFor(OperatingSystem.linux, () {
      return DynamicLibrary.open('libsqlite3.so.0');
    });
  });

  test('in-memory and persistent stores retrieve Japanese and Korean text', () async {
    final temporary = await Directory.systemTemp.createTemp('unicode_memory_');
    addTearDown(() => temporary.delete(recursive: true));

    final memory = InMemoryStore();
    await memory.upsertFact(_fact('jp', '今日の天気は日本でよい'));
    await memory.upsertFact(_fact('kr', '한국어 preferensi pengguna'));
    expect((await memory.searchForOwner('日本', ownerKey: 'user-1')).map((h) => h.id), contains('jp'));
    expect((await memory.searchForOwner('한국어', ownerKey: 'user-1')).map((h) => h.id), contains('kr'));

    final persistent = PersistentMemoryStore(dataDir: temporary.path);
    await persistent.upsertFact(_fact('jp', '今日の天気は日本でよい'));
    await persistent.upsertFact(_fact('kr', '한국어 preferensi pengguna'));
    expect((await persistent.searchForOwner('日本', ownerKey: 'user-1')).map((h) => h.id), contains('jp'));
    expect((await persistent.searchForOwner('한국어', ownerKey: 'user-1')).map((h) => h.id), contains('kr'));
  });

  test('layered memory retrieves CJK and rejects irrelevant or foreign entries', () {
    final memory = LayeredMemory()
      ..add(MemoryLayerType.semantic, '今日の天気は日本でよい', ownerKey: 'user-1')
      ..add(MemoryLayerType.semantic, 'rahasia pengguna lain', ownerKey: 'user-2')
      ..add(MemoryLayerType.semantic, 'entri legacy tanpa owner');

    final hits = memory.retrieve('日本', ownerKey: 'user-1');
    expect(hits.map((entry) => entry.text), contains('今日の天気は日本でよい'));
    expect(hits.every((entry) => entry.ownerKey == 'user-1'), isTrue);
    expect(memory.retrieve('tidak-ada', ownerKey: 'user-1'), isEmpty);
  });

  test('RAG lexical retrieval handles unspaced Chinese text', () async {
    final temporary = await Directory.systemTemp.createTemp('unicode_rag_');
    addTearDown(() => temporary.delete(recursive: true));
    final pipeline = RagPipeline(
      dense: BruteForceVectorIndex(),
      lexical: FtsIndex('${temporary.path}/fts.json'),
    );
    await pipeline.ingest('doc-cn', '今天天气很好我们去公园');
    final result = await pipeline.retrieve('公园');
    expect(result.hits.map((hit) => hit.chunk.docId), contains('doc-cn'));
  });

  test('SQLite fallback finds CJK text when FTS has no match', () async {
    final temporary = await Directory.systemTemp.createTemp('unicode_sqlite_');
    addTearDown(() => temporary.delete(recursive: true));
    final opened = await SqliteMemoryStore.tryOpen(
      '${temporary.path}/memory.db',
    );
    if (opened == null) {
      fail('SqliteMemoryStore harus tersedia di lingkungan test ini');
    }
    final store = opened;
    addTearDown(store.close);
    await store.upsertFact(_fact('jp', '今日は日本で過ごす'));
    final hits = await store.searchForOwner('日本', ownerKey: 'user-1');
    expect(hits.map((hit) => hit.id), contains('jp'));
  });
}
