import 'dart:io';

import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late FtsIndex fts;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('fts_audit_test_');
    fts = FtsIndex('${tmp.path}/fts.json');
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  test('teks CJK terindeks dan dapat dicari', () async {
    fts.upsert('1', 'favorit 寿司 makanan Jepang');
    final hits = fts.search('寿司');
    expect(hits, isNotEmpty, reason: r'tokenizer \w ASCII-only membuang '
        'teks CJK sama sekali — harus unicode-aware');
    expect(hits.first.id, '1');
  });

  test('teks beraksen non-Latin terindeks', () async {
    fts.upsert('2', 'kênpô hànoïensi àérien');
    expect(fts.search('hànoïensi'), isNotEmpty);
  });

  test('token satu karakter terindeks', () async {
    fts.upsert('3', 'model C versi 5');
    final hits = fts.search('C');
    expect(hits.map((h) => h.id), contains('3'),
        reason: 'token 1 karakter ("C", "5") tidak boleh dibuang');
  });

  test('save atomik: tidak ada file .tmp tersisa dan load ulang utuh',
      () async {
    fts.upsert('a', 'kucing oren tidur');
    await fts.save();
    expect(File('${fts.path}.tmp').existsSync(), isFalse,
        reason: 'tmp harus di-rename, bukan ditinggal');

    final fts2 = FtsIndex(fts.path);
    await fts2.load();
    expect(fts2.search('kucing'), isNotEmpty);
  });

  test('remove mengosongkan posting (GC) tanpa mengubah hasil lain',
      () async {
    fts.upsert('x', 'istilah unik bersama');
    fts.upsert('y', 'istilah lain bersama');
    fts.remove('x');
    final hits = fts.search('unik');
    expect(hits, isEmpty);
    expect(fts.search('bersama').map((h) => h.id), ['y']);
  });
}
