import 'dart:io';

import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late FtsIndex lexical;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('rag_dedup_lifecycle_');
    lexical = FtsIndex('${tmp.path}/fts.json');
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  RagPipeline pipeline(MinHashDedup dedup) {
    final dense = BruteForceVectorIndex();
    return RagPipeline(
      dense: dense,
      lexical: lexical,
      embedder: (text) async {
        final v = List<double>.filled(8, 0);
        for (final t in text.toLowerCase().split(RegExp(r'\W+'))) {
          if (t.isEmpty) continue;
          v[t.hashCode.abs() % 8] += 1;
        }
        return v;
      },
      dedup: dedup,
    );
  }

  const docA =
      'Tiko agent menjalankan pipeline RAG dengan chunking '
      'semantik dan reranker deterministik untuk memori jangka panjang.';

  test('lastDedupSkip direset saat ingest berikutnya tidak duplikat', () async {
    final p = pipeline(MinHashDedup(jaccardThreshold: 0.5));
    await p.ingest('d1', docA);
    expect(p.lastDedupSkip, isNull);

    final r2 = await p.ingest('d2', '$docA Sistem ini berjalan offline.');
    expect(r2, isEmpty, reason: 'near-duplicate harus dilewati');
    expect(p.lastDedupSkip, isNotNull);

    await p.ingest('d3', 'Catatan lain yang sama sekali berbeda isinya.');
    expect(
      p.lastDedupSkip,
      isNull,
      reason:
          'kontrak field: null bila ingest terakhir tidak melewati '
          'dedup — skip lama tidak boleh tertinggal',
    );
  });

  test('remove lalu re-ingest versi revisi tidak dianggap duplikat', () async {
    final p = pipeline(MinHashDedup(jaccardThreshold: 0.5));
    await p.ingest('d1', docA);

    await p.remove('d1');

    final revised =
        '$docA Versi revisi dengan tambahan detail deployment Termux.';
    final chunks = await p.ingest('d1', revised);
    expect(
      chunks,
      isNotEmpty,
      reason:
          'dokumen lama sudah di-remove — registry dedup juga harus '
          'dibersihkan agar revisi bisa masuk',
    );
  });
}
