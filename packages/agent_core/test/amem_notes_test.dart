// Test A-Mem (docs/70, arXiv 2502.12110): keyword generation, contextual
// description, link generation, note evolution, retrieval satu hop,
// persistence JSON — semuanya deterministik (clock injectable).

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

DateTime _fixed(int minutes) =>
    DateTime.utc(2026, 12, 15).add(Duration(minutes: minutes));

AmemMemory _memory() => AmemMemory(clock: () => _fixed(0));

void main() {
  group('tokenizer & jaccard', () {
    test('token dibersihkan stopword & 1 karakter', () {
      final t = AmemMemory.tokenize(
        'User suka kopi dan IT di Bandung; a I of',
      );
      expect(t, containsAll(['user', 'suka', 'kopi', 'bandung']));
      expect(t.contains('dan'), isFalse);
      expect(t.contains('di'), isFalse);
      expect(t.contains('a'), isFalse);
      expect(t.contains('of'), isFalse);
    });

    test('jaccard dasar', () {
      expect(AmemMemory.jaccard({'a', 'b'}, {'a', 'b'}), 1.0);
      expect(AmemMemory.jaccard({'a'}, {'b'}), 0.0);
      expect(AmemMemory.jaccard({}, {'a'}), 0.0);
      expect(AmemMemory.jaccard({'a', 'b'}, {'a', 'c'}), closeTo(1 / 3, 1e-9));
    });
  });

  group('add & link generation', () {
    test('catatan baru mendapat id, konteks, keyword', () {
      final m = _memory();
      final out = m.add('Customer suka kopi arabika. Pengiriman ke Bandung.');
      expect(out.evolvedFromId, isNull);
      expect(out.note, isNotNull);
      expect(m.length, 1);
      expect(out.note!.keywords, containsAll(['customer', 'kopi', 'bandung']));
      expect(out.note!.context, contains('kopi'));
    });

    test('k similarity cukup → tautan dua arah terbentuk', () {
      final m = _memory();
      final a = m.add('Pelanggan bandung pesan kopi arabika gayo').note!;
      final b = m.add('Kopi arabika gayo dikirim ke bandung tiap senin')
          .note!;
      expect(a.links.containsKey(b.id), isTrue, reason: '$a');
      expect(b.links.containsKey(a.id), isTrue);
      expect(m.related(b.id).map((r) => r.note.id), contains(a.id));
    });

    test('catatan tak relevan tidak bertaut', () {
      final m = _memory();
      m.add('Server deploy docker compose malam ini');
      final b = m.add('Resep rendang padang santan kelapa');
      expect(b.linkedIds, isEmpty);
    });
  });

  group('note evolution', () {
    test('konten sangat mirip meng-evolve catatan lama, bukan duplikat',
        () async {
      final m = _memory();
      final first = m.add('Pelanggan bandung pesan kopi arabika gayo').note!;
      final out = m.add('Pelanggan bandung pesan kopi arabika gayo tiap senin');
      expect(out.evolvedFromId, first.id);
      expect(m.length, 1);
      expect(first.evolutionCount, 1);
      expect(first.keywords, contains('senin'));
      expect(first.history, isNotEmpty);
    });

    test('konten berbeda → catatan baru (tidak evolve)', () {
      final m = _memory();
      m.add('Server deploy docker compose malam ini');
      final out = m.add('Resep rendang padang santan kelapa');
      expect(out.evolvedFromId, isNull);
      expect(m.length, 2);
    });
  });

  group('search', () {
    test('skor langsung + bonus tetangga satu hop', () {
      final m = _memory();
      final a = m.add('Pelanggan bandung pesan kopi arabika gayo').note!;
      m.add('Kopi arabika gayo dikirim ke bandung tiap senin');
      final unrelated = m.add('Resep rendang padang santan kelapa').note!;
      final hits = m.search('pesan kopi bandung');
      expect(hits.first.note.id, a.id);
      // Tetangga ter-link ikut terangkat via bonus; unrelated tetap di bawah.
      final unrelatedHit = hits.where((h) => h.note.id == unrelated.id);
      if (unrelatedHit.isNotEmpty) {
        expect(unrelatedHit.single.score, lessThan(hits.first.score));
      }
    });

    test('query tanpa overlap → hasil kosong', () {
      final m = _memory();
      m.add('Pelanggan bandung pesan kopi arabika gayo');
      expect(m.search('xyzq'), isEmpty);
    });
  });

  group('remove & persistence', () {
    test('remove memutus tautan dua arah', () {
      final m = _memory();
      final a = m.add('Pelanggan bandung pesan kopi arabika gayo').note!;
      final b = m.add('Kopi arabika gayo dikirim ke bandung tiap senin').note!;
      expect(m.remove(a.id), isTrue);
      expect(b.links.containsKey(a.id), isFalse);
      expect(m.remove(a.id), isFalse);
    });

    test('JSON roundtrip mempertahankan keyword, link, evolusi', () {
      final m = _memory();
      final a = m.add('Pelanggan bandung pesan kopi arabika gayo').note!;
      m.add('Kopi arabika gayo dikirim ke bandung tiap senin');
      final json = m.toJson();
      final m2 = AmemMemory(clock: () => _fixed(10));
      m2.loadJson(json);
      final restored = m2.byId(a.id)!;
      expect(restored.content, a.content);
      expect(restored.keywords, a.keywords);
      expect(restored.evolutionCount, a.evolutionCount);
      expect(restored.links.length, a.links.length);
    });
  });
}
