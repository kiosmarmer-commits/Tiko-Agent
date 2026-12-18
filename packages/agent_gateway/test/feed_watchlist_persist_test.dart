import 'dart:io';

import 'package:agent_gateway/agent_gateway.dart';
import 'package:test/test.dart';

/// Persistensi feed watchlist: tulis atomik (tmp + rename) — crash di
/// tengah penulisan tidak boleh merusak watchlist, dan tidak boleh ada
/// file `.tmp` yang tertinggal.
void main() {
  late Directory tmp;
  late String watchPath;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('feed_watch_atomic_');
    watchPath = '${tmp.path}/feeds_watch.json';
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  test('add lalu list: data utuh dan tidak ada file tmp tertinggal', () {
    final registry = FeedWatchlistRegistry(path: watchPath);
    registry.add('https://contoh.id/feed.xml');
    registry.add('https://contoh.id/blog/rss');

    final entries = registry.list();
    expect(entries, hasLength(2));
    expect(File(watchPath).existsSync(), isTrue);
    expect(
      File(watchPath).readAsStringSync(),
      contains('https://contoh.id/feed.xml'),
    );

    final tmpFiles = tmp.listSync().whereType<File>().where(
      (f) => f.path.endsWith('.tmp'),
    );
    expect(tmpFiles, isEmpty, reason: 'tmp wajib di-rename, tidak tertinggal');
  });

  test('remove lalu persist ulang tetap konsisten', () {
    final registry = FeedWatchlistRegistry(path: watchPath);
    final entry = registry.add('https://contoh.id/feed.xml');
    expect(registry.remove(entry.id), isTrue);
    expect(registry.list(), isEmpty);
    expect(
      tmp.listSync().whereType<File>().where((f) => f.path.endsWith('.tmp')),
      isEmpty,
    );
  });

  test('file korup dari crash lama → fail-soft kosong', () {
    File(watchPath).writeAsStringSync('{"version":1,"feeds":[{"corupt');
    final registry = FeedWatchlistRegistry(path: watchPath);
    expect(registry.list(), isEmpty);
  });
}
