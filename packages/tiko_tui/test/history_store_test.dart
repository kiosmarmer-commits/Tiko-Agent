import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_tui/tiko_tui.dart';

void main() {
  late Directory dir;
  late String path;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('tui_history_test');
    path = '${dir.path}/history.txt';
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('save → load roundtrip dan file tmp tidak tertinggal', () async {
    final store = TuiHistoryStore(path);
    await store.save(['alpha', 'beta']);
    expect(File(path).readAsStringSync(), 'alpha\nbeta\n');

    await store.save(['alpha', 'beta', 'gamma']);
    expect(store.load(), ['alpha', 'beta', 'gamma']);

    final leftovers = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.tmp'))
        .toList();
    expect(leftovers, isEmpty);
  });

  test('load memotong ke limit dan melewatkan baris kosong', () async {
    final store = TuiHistoryStore(path);
    await store.save(['a', '', 'b', 'c']);
    expect(store.load(limit: 2), ['b', 'c']);
  });

  test('load pada file yang belum ada mengembalikan kosong', () {
    final store = TuiHistoryStore(path);
    expect(store.load(), isEmpty);
  });
}
