import 'dart:ffi';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';
import 'package:sqlite3/open.dart';
import 'package:test/test.dart';

void main() {
  setUpAll(() {
    open.overrideFor(OperatingSystem.linux, () {
      return DynamicLibrary.open('libsqlite3.so.0');
    });
  });

  late Directory tmp;
  late SqliteMemoryStore store;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('sqlite_del_embed_test_');
    final opened = await SqliteMemoryStore.tryOpen(
      '${tmp.path}/mem.db',
      vectorIndex: BruteForceVectorIndex(),
      embedder: (text) async => [text.length.toDouble(), 1.0, 2.0],
    );
    if (opened == null) {
      fail('SqliteMemoryStore harus tersedia di lingkungan test ini');
    }
    store = opened;
  });

  tearDown(() async {
    store.close();
    await tmp.delete(recursive: true);
  });

  test('deleteFact menghapus baris embedding dan entri index aktif', () async {
    await store.upsertFact(
      const Fact(id: 'f1', text: 'preferensi kopi pengguna adalah manual brew'),
    );
    final idx = store.vectorIndex as BruteForceVectorIndex;
    expect(idx.length, 1);
    final embRows =
        store.db.select('SELECT COUNT(*) AS c FROM embeddings').first['c']
            as int;
    expect(embRows, 1);

    expect(await store.deleteFact('f1'), isTrue);

    final embAfter =
        store.db.select('SELECT COUNT(*) AS c FROM embeddings').first['c']
            as int;
    expect(
      embAfter,
      0,
      reason:
          'embedding yang dibiarkan membangkitkan fakta terhapus di '
          'index durabel dan warm-up restart',
    );
    expect(idx.length, 0, reason: 'index aktif juga harus dibersihkan');

    final hits = await store.search('kopi manual brew');
    expect(hits, isEmpty);
  });
}
