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
    tmp = await Directory.systemTemp.createTemp('sqlite_audit_test_');
    final opened = await SqliteMemoryStore.tryOpen('${tmp.path}/mem.db');
    if (opened == null) {
      fail('SqliteMemoryStore harus tersedia di lingkungan test ini');
    }
    store = opened;
  });

  tearDown(() async {
    store.close();
    await tmp.delete(recursive: true);
  });

  test('teks yang sekadar menyebut "password" tetap tersimpan', () async {
    await store.upsertFact(const Fact(
      id: 'wifi',
      text: 'saya lupa password wifi rumah',
    ));
    final hits = await store.search('password wifi');
    expect(hits, isNotEmpty, reason: 'sebutan kata bukan kredensial — '
        'fakta tidak boleh dibuang diam-diam');
    expect(hits.first.text, contains('password wifi'));
  });

  test('pola kredensial eksplisit ditolak dengan error', () async {
    await expectLater(
      store.upsertFact(const Fact(
        id: 'leak',
        text: 'password: hunter2',
      )),
      throwsArgumentError,
    );
    final hits = await store.search('hunter2');
    expect(hits, isEmpty, reason: 'penugasan nilai kredensial ditolak');
  });

  test('fakta panjang ditolak dengan error yang jelas', () async {
    await expectLater(
      store.upsertFact(Fact(
        id: 'long',
        text: 'x' * 301,
      )),
      throwsArgumentError,
    );
    final hits = await store.search('xxx');
    expect(hits, isEmpty);
  });

  test('FTS tersinkron saat kolom facts.text diubah langsung (trigger)',
      () async {
    await store.upsertFact(const Fact(
      id: 'sync',
      text: 'resep lama',
    ));
    store.db.execute(
      "UPDATE facts SET text = 'resep-baru-unik' WHERE id = 'sync'",
    );
    final hits = await store.search('resep-baru-unik');
    expect(hits, isNotEmpty, reason: 'jalur lain yang mengubah facts.text '
        'tidak boleh membuat indeks FTS basi');
  });

  test('review mengubah state dan provenance tanpa menghapus fakta', () async {
    await store.upsertFact(const Fact(
      id: 'review-sqlite',
      text: 'Kandidat yang menunggu keputusan pengguna',
      provenance: Provenance.agent,
      state: 'pending',
      ttlDays: 14,
    ));
    expect(await store.reviewFact(
      'review-sqlite',
      state: 'active',
      provenance: Provenance.user,
    ), isTrue);
    final reviewed = await store.factById('review-sqlite');
    expect(reviewed?.state, 'active');
    expect(reviewed?.provenance, Provenance.user);
    expect(reviewed?.ttlDays, 14);
  });

  test("LIKE fallback: '_' adalah literal, bukan wildcard", () async {
    await store.upsertFact(const Fact(
      id: 'f1',
      text: 'nama_file_tunggal',
    ));
    await store.upsertFact(const Fact(
      id: 'f2',
      text: 'nama file tunggal',
    ));
    // Paksa jalur LIKE: hapus tabel FTS sehingga jalur utama melempar dan
    // masuk fallback (pola dari penanganan error _search).
    store.db.execute('DROP TABLE facts_fts');
    final hits = await store.search('file_tunggal');
    expect(hits.map((h) => h.id), ['f1'], reason: 'underscore harus dicocokkan '
        'literal agar query tidak melebar diam-diam');
  });
}
