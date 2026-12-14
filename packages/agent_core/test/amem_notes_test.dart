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
    test('token dibersihkan stopword & 1 karakter', () async {
      final t = AmemMemory.tokenize(
        'User suka kopi dan IT di Bandung; a I of',
      );
      expect(t, containsAll(['user', 'suka', 'kopi', 'bandung']));
      expect(t.contains('dan'), isFalse);
      expect(t.contains('di'), isFalse);
      expect(t.contains('a'), isFalse);
      expect(t.contains('of'), isFalse);
    });

    test('jaccard dasar', () async {
      expect(AmemMemory.jaccard({'a', 'b'}, {'a', 'b'}), 1.0);
      expect(AmemMemory.jaccard({'a'}, {'b'}), 0.0);
      expect(AmemMemory.jaccard({}, {'a'}), 0.0);
      expect(AmemMemory.jaccard({'a', 'b'}, {'a', 'c'}), closeTo(1 / 3, 1e-9));
    });
  });

  group('add & link generation', () {
    test('catatan baru mendapat id, konteks, keyword', () async {
      final m = _memory();
      final out = await m.add('Customer suka kopi arabika. Pengiriman ke Bandung.');
      expect(out.evolvedFromId, isNull);
      expect(out.note, isNotNull);
      expect(m.length, 1);
      expect(out.note!.keywords, containsAll(['customer', 'kopi', 'bandung']));
      expect(out.note!.context, contains('kopi'));
    });

    test('k similarity cukup → tautan dua arah terbentuk', () async {
      final m = _memory();
      final a = (await m.add('Pelanggan bandung pesan kopi arabika gayo')).note!;
      final b =
          (await m.add('Kopi arabika gayo dikirim ke bandung tiap senin'))
              .note!;
      expect(a.links.containsKey(b.id), isTrue, reason: '$a');
      expect(b.links.containsKey(a.id), isTrue);
      expect(m.related(b.id).map((r) => r.note.id), contains(a.id));
    });

    test('catatan tak relevan tidak bertaut', () async {
      final m = _memory();
      await m.add('Server deploy docker compose malam ini');
      final b = await m.add('Resep rendang padang santan kelapa');
      expect(b.linkedIds, isEmpty);
    });
  });

  group('note evolution', () {
    test('konten sangat mirip meng-evolve catatan lama, bukan duplikat',
        () async {
      final m = _memory();
      final first = (await m.add('Pelanggan bandung pesan kopi arabika gayo')).note!;
      final out = await m.add('Pelanggan bandung pesan kopi arabika gayo tiap senin');
      expect(out.evolvedFromId, first.id);
      expect(m.length, 1);
      expect(first.evolutionCount, 1);
      expect(first.keywords, contains('senin'));
      expect(first.history, isNotEmpty);
    });

    test('konten berbeda → catatan baru (tidak evolve)', () async {
      final m = _memory();
      await m.add('Server deploy docker compose malam ini');
      final out = await m.add('Resep rendang padang santan kelapa');
      expect(out.evolvedFromId, isNull);
      expect(m.length, 2);
    });
  });

  group('search', () {
    test('skor langsung + bonus tetangga satu hop', () async {
      final m = _memory();
      final a = (await m.add('Pelanggan bandung pesan kopi arabika gayo')).note!;
      await m.add('Kopi arabika gayo dikirim ke bandung tiap senin');
      final unrelated = (await m.add('Resep rendang padang santan kelapa')).note!;
      final hits = await m.search('pesan kopi bandung');
      expect(hits.first.note.id, a.id);
      // Tetangga ter-link ikut terangkat via bonus; unrelated tetap di bawah.
      final unrelatedHit = hits.where((h) => h.note.id == unrelated.id);
      if (unrelatedHit.isNotEmpty) {
        expect(unrelatedHit.single.score, lessThan(hits.first.score));
      }
    });

    test('query tanpa overlap → hasil kosong', () async {
      final m = _memory();
      await m.add('Pelanggan bandung pesan kopi arabika gayo');
      expect(await m.search('xyzq'), isEmpty);
    });
  });

  group('remove & persistence', () {
    test('remove memutus tautan dua arah', () async {
      final m = _memory();
      final a = (await m.add('Pelanggan bandung pesan kopi arabika gayo')).note!;
      final b = (await m.add('Kopi arabika gayo dikirim ke bandung tiap senin')).note!;
      expect(m.remove(a.id), isTrue);
      expect(b.links.containsKey(a.id), isFalse);
      expect(m.remove(a.id), isFalse);
    });

    test('JSON roundtrip mempertahankan keyword, link, evolusi', () async {
      final m = _memory();
      final a = (await m.add('Pelanggan bandung pesan kopi arabika gayo')).note!;
      await m.add('Kopi arabika gayo dikirim ke bandung tiap senin');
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

  group('semantic (embed opsional, docs/71)', () {
    // Embedder deterministik: hash token sederhana → vektor 16 dimensi.
    List<double> fakeVec(String text) {
      final v = List<double>.filled(16, 0);
      for (final t in AmemMemory.tokenize(text)) {
        v[t.hashCode.abs() % 16] += 1;
      }
      final n = v.fold<double>(0, (a, b) => a + b * b);
      if (n == 0) return v;
      return [for (final x in v) x / n];
    }

    test('cosine dasar', () {
      expect(AmemMemory.cosine([1, 0], [1, 0]), 1.0);
      expect(AmemMemory.cosine([1, 0], [0, 1]), 0.0);
      expect(AmemMemory.cosine([1, 2], [2, 4]), closeTo(1.0, 1e-9));
      expect(AmemMemory.cosine([1, 2], [3, 4, 5]), 0.0);
      expect(AmemMemory.cosine(null, [1]), 0.0);
      expect(AmemMemory.cosine([], [1]), 0.0);
    });

    test('parafrase (jaccard rendah, cosine tinggi) ikut bertaut', () async {
      final m = AmemMemory(
        clock: () => _fixed(0),
        embed: (text) async => fakeVec(text),
      );
      final a =
          (await m.add('Pelanggan bandung pesan kopi arabika gayo')).note!;
      // Jaccard literal hanya 0.1 (< linkThreshold) — tanpa embedding
      // pasangan ini TIDAK bertaut; cosine token-hash menaikkan skor.
      final b = (await m.add('Pembeli memesan biji kopi dari roastery')).note!;
      final linked = a.links.containsKey(b.id) || b.links.containsKey(a.id);
      expect(linked, isTrue, reason: 'paraphrase should link semantically');
    });

    test('tanpa embedder: pasangan jaccard-rendah tetap tidak bertaut',
        () async {
      final m = AmemMemory(clock: () => _fixed(0));
      final a =
          (await m.add('Pelanggan bandung pesan kopi arabika gayo')).note!;
      final b = (await m.add('Pembeli memesan biji kopi dari roastery')).note!;
      expect(a.links.containsKey(b.id), isFalse);
      expect(b.links.containsKey(a.id), isFalse);
    });

    test('embedder gagal → fallback Jaccard, tidak melempar', () async {
      final m = AmemMemory(
        clock: () => _fixed(0),
        embed: (text) async => throw StateError('embedder down'),
      );
      final a = (await m.add('Pelanggan bandung pesan kopi arabika gayo')).note!;
      final b =
          (await m.add('Kopi arabika gayo dikirim ke bandung tiap senin'))
              .note!;
      expect(a.links.containsKey(b.id) || b.links.containsKey(a.id), isTrue);
    });

    test('vektor dipersist di JSON roundtrip', () async {
      final m = AmemMemory(
        clock: () => _fixed(0),
        embed: (text) async => fakeVec(text),
      );
      final a = (await m.add('Pelanggan bandung pesan kopi arabika gayo')).note!;
      final json = m.toJson();
      final m2 = AmemMemory(clock: () => _fixed(10));
      m2.loadJson(json);
      expect(m2.byId(a.id)!.vector, isNotNull);
      expect(m2.byId(a.id)!.vector!.length, 16);
    });
  });
}
