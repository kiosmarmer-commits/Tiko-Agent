import 'package:agent_tools/agent_tools.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

ErrorMemoryEntry _entry(String cause, String fix, List<String> tokens) =>
    ErrorMemoryEntry(
      signature: tokens.join(' '),
      cause: cause,
      fix: fix,
      tokens: tokens.toSet(),
    );

void main() {
  test('hint terbentuk dari pasangan cause+fix yang cocok dengan query',
      () async {
    final store = ErrorMemoryStore();
    await store.record(_entry(
      'flutter pub get gagal resolve versi',
      'jalankan dart pub upgrade --major-versions di root workspace',
      ['flutter', 'pub', 'get', 'resolve', 'versi', 'gagal'],
    ));
    final engine = CounterfactualHintEngine(store: store);

    final block = await engine.hintBlockFor(
        'flutter pub get saya selalu gagal resolve versi dependency');

    expect(block, isNotNull);
    expect(block, contains('[HINT KONTRAFAKTUAL'));
    expect(block, contains('Sebelum melakukan flutter pub get gagal'));
    expect(block, contains('cek dulu:'));
  });

  test('query tak relevan → null (pemicu berkondisi, bukan spam)', () async {
    final store = ErrorMemoryStore();
    await store.record(_entry(
      'port sudah dipakai',
      'matikan proses lama sebelum restart daemon',
      ['port', 'sudah', 'dipakai', 'daemon'],
    ));
    final engine = CounterfactualHintEngine(store: store);

    expect(await engine.hintBlockFor('resep rendang padang'), isNull);
  });

  test('entri tanpa fix tidak menghasilkan hint', () async {
    final store = ErrorMemoryStore();
    await store.record(_entry(
      'kredensial hilang',
      '',
      ['kredensial', 'hilang'],
    ));
    final engine = CounterfactualHintEngine(store: store);
    expect(await engine.hintBlockFor('kredensial hilang saat deploy'), isNull);
  });

  test('cap jumlah hint dan panjang blok', () async {
    final store = ErrorMemoryStore();
    for (var i = 0; i < 5; i++) {
      await store.record(_entry(
        'build gagal pada modul $i karena cache rusak',
        'bersihkan cache build lalu build ulang dari root',
        ['build', 'gagal', 'modul', 'cache', 'rusak', 'm$i'],
      ));
    }
    final engine = CounterfactualHintEngine(store: store);
    final block = await engine.hintBlockFor(
        'build gagal modul 1 cache rusak m1 m2 m3 m4 m0');
    expect(block, isNotNull);
    expect('- '.allMatches(block!).length, lessThanOrEqualTo(2));
    expect(block.length, lessThanOrEqualTo(700));
  });

  test('store error → null (never-raises)', () async {
    final engine = CounterfactualHintEngine(
      store: ErrorMemoryStore(persistPath: '/proc/1/tidak-boleh/errors.json'),
    );
    expect(await engine.hintBlockFor('apapun'), isNull);
  });
}
