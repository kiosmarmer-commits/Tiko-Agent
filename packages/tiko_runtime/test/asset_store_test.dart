// docs/80 — AssetStore: identitas sha256 deterministik, dedup, allowlist
// mime, cap ukuran, dan fail-closed id/traversal + integritas konten.
import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko_asset_store_');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  AssetStore store({int maxBytes = 25 * 1024 * 1024, String baseUrl = ''}) =>
      AssetStore(
        root: '${temp.path}/assets',
        maxBytes: maxBytes,
        publicBaseUrl: baseUrl,
      );

  test('save menghasilkan id sha256 + URL publik deterministik', () async {
    final s = store(baseUrl: 'https://tiko.example.com');
    final a = await s.save([1, 2, 3], 'image/png', filename: 'snap.png');
    final b = await s.save([1, 2, 3], 'image/png');
    expect(a['id'], b['id']);
    expect(a['id'], hasLength(64));
    expect(a['url'], 'https://tiko.example.com/v1/assets/${a['id']}');
    expect(a['mime'], 'image/png');
    expect(a['filename'], 'snap.png');
  });

  test('dedup: konten sama hanya satu file di disk', () async {
    final s = store(baseUrl: 'https://x.example');
    await s.save([9, 9, 9], 'image/jpeg');
    await s.save([9, 9, 9], 'image/jpeg');
    expect(Directory('${temp.path}/assets').listSync().length, 1);
  });

  test('mime di luar allowlist ditolak (ArgumentError)', () async {
    final s = store(baseUrl: 'https://x.example');
    expect(
      () => s.save([1], 'application/zip'),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('aset kosong ditolak', () async {
    final s = store(baseUrl: 'https://x.example');
    expect(() => s.save(const [], 'image/png'), throwsA(isA<ArgumentError>()));
  });

  test('cap ukuran ditegakkan', () async {
    final s = store(maxBytes: 8, baseUrl: 'https://x.example');
    expect(
      () => s.save(List.filled(9, 65), 'image/png'),
      throwsA(isA<ArgumentError>()),
    );
    await s.save(List.filled(8, 65), 'image/png');
  });

  test('base URL kosong → gagal jujur (StateError), tidak menulis disk',
      () async {
    final s = store();
    expect(
      () => s.save([1, 2, 3], 'image/png'),
      throwsA(isA<StateError>()),
    );
    expect(Directory('${temp.path}/assets').existsSync(), isFalse);
  });

  test('read roundtrip + integritas; id asing → null', () async {
    final s = store(baseUrl: 'https://x.example');
    final saved = await s.save([1, 2, 3], 'image/png');
    final read = s.read(saved['id'] as String);
    expect(read, isNotNull);
    expect(read!['mime'], 'image/png');
    expect(read['bytes'], isA<List<int>>());

    expect(s.read('${'a' * 64}'), isNull);
    expect(s.read('../../etc/passwd'), isNull);
    expect(s.read(''), isNull);
  });

  test('file yang diubah manual → integritas gagal → null (fail-closed)',
      () async {
    final s = store(baseUrl: 'https://x.example');
    final saved = await s.save([1, 2, 3], 'image/png');
    final id = saved['id'] as String;
    final file = File('${temp.path}/assets/$id.png');
    await file.writeAsBytes([9, 9, 9]);
    expect(s.read(id), isNull);
  });

  test('read sebelum ada direktori → null, tidak throw', () {
    expect(store().read('${'0' * 64}'), isNull);
  });
}
