import 'dart:io';

import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  test('T3 — kalimat CJK terindeks sebagai bigram dan bisa dicari per kata',
      () async {
    final tmp = Directory.systemTemp.createTempSync('fts_cjk_');
    final fts = FtsIndex('${tmp.path}/fts.json');
    fts.upsert('1', '今天天气很好我们去公园');
    fts.upsert('2', 'Pengguna tinggal di Jakarta');

    final hits = fts.search('天气');
    expect(hits, isNotEmpty);
    expect(hits.first.id, '1');

    // Bigram tengah kalimat juga cocok (bukan hanya prefix).
    expect(fts.search('公园'), isNotEmpty);
    // Teks Latin tidak terpengaruh perubahan tokenizer.
    expect(fts.search('Jakarta').first.id, '2');
    tmp.deleteSync(recursive: true);
  });

  test('T3 — token campur Latin+CJK: segmen Latin tetap utuh', () async {
    final tmp = Directory.systemTemp.createTempSync('fts_mixed_');
    final fts = FtsIndex('${tmp.path}/fts.json');
    fts.upsert('1', '使用Flutter开发应用');

    expect(fts.search('Flutter'), isNotEmpty);
    expect(fts.search('开发'), isNotEmpty);
    tmp.deleteSync(recursive: true);
  });
}
