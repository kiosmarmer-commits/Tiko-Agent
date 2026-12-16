import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  group('MinHashDedup (docs/103)', () {
    const docA =
        'Tiko agent menjalankan pipeline RAG dengan chunking semantik '
        'dan reranker deterministik untuk memori jangka panjang.';

    test('duplikat persis terdeteksi', () {
      final dedup = MinHashDedup();
      dedup.add('a', docA);
      final r = dedup.findDuplicate(docA);
      expect(r.isDuplicate, isTrue);
      expect(r.duplicateOf, 'a');
      expect(r.similarity, closeTo(1.0, 0.001));
    });

    test('near-duplicate (jaccard tinggi) terdeteksi', () {
      final dedup = MinHashDedup(jaccardThreshold: 0.5);
      dedup.add('a', docA);
      final near = '$docA Sistem ini berjalan offline.';
      final r = dedup.findDuplicate(near);
      expect(r.isDuplicate, isTrue);
      expect(r.duplicateOf, 'a');
      expect(r.similarity, greaterThan(0.5));
      expect(r.similarity, lessThan(1.0));
    });

    test('teks berbeda tidak dianggap duplikat', () {
      final dedup = MinHashDedup();
      dedup.add('a', docA);
      const other =
          'Kucing oren tidur di atas meja kayu sambil menunggu makanan '
          'pagi ini di teras rumah nenek.';
      final r = dedup.findDuplicate(other);
      expect(r.isDuplicate, isFalse);
    });

    test('fail-open: dokumen pendek tanpa shingle', () {
      final dedup = MinHashDedup();
      dedup.add('a', docA);
      final r = dedup.findDuplicate('ab');
      expect(r.isDuplicate, isFalse);
      expect(r.similarity, 0.0);
    });

    test('remove menghapus entri dari indeks LSH', () {
      final dedup = MinHashDedup();
      dedup.add('a', docA);
      dedup.remove('a');
      expect(dedup.findDuplicate(docA).isDuplicate, isFalse);
      expect(dedup.size, 0);
    });

    test('threshold menentukan keputusan duplikat', () {
      final loose = MinHashDedup(jaccardThreshold: 0.3);
      final strict = MinHashDedup(jaccardThreshold: 0.99);
      loose.add('a', docA);
      strict.add('a', docA);
      final near = '$docA Ada modul tambahan di akhir kalimat ini.';
      expect(loose.findDuplicate(near).isDuplicate, isTrue);
      expect(strict.findDuplicate(near).isDuplicate, isFalse);
    });

    test('stats bebas konten dan konsisten', () {
      final dedup = MinHashDedup();
      dedup.add('a', docA);
      final s = dedup.stats();
      expect(s['entries'], 1);
      expect(s['num_permutations'], 64);
      expect(s['rows_per_band'], 4);
      expect(s['threshold'], 0.9);
    });
  });
}
