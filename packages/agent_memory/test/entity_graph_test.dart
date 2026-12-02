import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

Fact _fact(String id, String text) => Fact(
      id: id,
      text: text,
      state: 'active',
      createdAt: DateTime.utc(2025, 1, 1),
    );

void main() {
  group('EntityGraphMemory (F29, HippoRAG-style)', () {
    test('HG-1 ekstraksi entitas deterministik: rangkaian kapital + kutip',
        () {
      final entities = EntityGraphMemory.extractEntities(
        'Alice bekerja di PT Maju Jaya sejak 2020, proyek "Atlas".',
      );
      expect(entities, contains('Alice'));
      expect(entities, contains('PT Maju Jaya'));
      expect(entities, contains('Atlas'));
      expect(
        EntityGraphMemory.extractEntities('budi makan nasi'),
        isEmpty,
        reason: 'teks tanpa kapital tidak menghasilkan entitas',
      );
    });

    test('HG-2 multi-hop dua langkah: Alice → Acme → Paris', () {
      final g = EntityGraphMemory(path: '/tmp/tiko_hg.json');
      final facts = {
        'f1': _fact('f1', 'Alice works at Acme Corp.'),
        'f2': _fact('f2', 'Acme Corp is headquartered in Paris.'),
        'f3': _fact('f3', 'Paris is the capital of France.'),
      };
      g.indexFacts(facts.values);
      final hits = g.search('Where does Alice work city?', facts: facts);
      expect(hits, isNotEmpty);
      final ids = hits.map((h) => h.factId).toList();
      expect(ids, contains('f1'), reason: 'fakta seed langsung diranking');
      expect(ids, contains('f2'),
          reason: 'multi-hop 1: Acme perantara — tak mungkin FTS kata');
      expect(ids, contains('f3'),
          reason: 'multi-hop 2: Paris → France melalui Acme');
      final f1 = hits.firstWhere((h) => h.factId == 'f1');
      final f2 = hits.firstWhere((h) => h.factId == 'f2');
      final f3 = hits.firstWhere((h) => h.factId == 'f3');
      expect(f1.score, greaterThan(f2.score),
          reason: 'fakta seed massanya lebih besar dari hop 1');
      expect(f2.score, greaterThan(f3.score),
          reason: 'hop 1 massanya lebih besar dari hop 2');
      expect(f2.hops, 1);
      expect(f3.hops, 2);
      expect(f1.matchedEntities, contains('Alice'));
    });

    test('HG-3 hasil deterministik — dua eksekusi identik', () {
      List<Map<String, dynamic>> build() {
        final g = EntityGraphMemory(path: '/tmp/tiko_hg_det.json');
        final facts = {
          'f1': _fact('f1', 'Bob joined Vertex Labs.'),
          'f2': _fact('f2', 'Vertex Labs partners with Orbit Inc.'),
          'f3': _fact('f3', 'Orbit Inc builds rockets.'),
        };
        g.indexFacts(facts.values);
        return g.search('Bob rockets?', facts: facts)
            .map((h) => h.toJson())
            .toList();
      }
      final a = build();
      final b = build();
      expect(a, b);
    });

    test('HG-4 query tanpa entitas cocok → kosong (fail-closed)', () {
      final g = EntityGraphMemory(path: '/tmp/tiko_hg_fc.json');
      final facts = {'f1': _fact('f1', 'Alice works at Acme Corp.')};
      g.indexFacts(facts.values);
      expect(g.search('zebra unlimited', facts: facts), isEmpty);
      expect(g.search('', facts: facts), isEmpty);
    });

    test('HG-5 persist roundtrip dan file korup mulai kosong', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_hg');
      final path = '${dir.path}/entity_graph.json';
      final g = EntityGraphMemory(path: path);
      g.indexFacts([
        _fact('f1', 'Alice works at Acme Corp.'),
        _fact('f2', 'Acme Corp is headquartered in Paris.'),
      ]);
      final before = g.search('Alice', facts: {
        'f1': _fact('f1', 'Alice works at Acme Corp.'),
        'f2': _fact('f2', 'Acme Corp is headquartered in Paris.'),
      });
      expect(before, isNotEmpty);

      final reloaded = EntityGraphMemory(path: path)..load();
      expect(reloaded.entityCount, 3,
          reason: 'Alice, Acme Corp, Paris');
      final after = reloaded.search('Alice', facts: {
        'f1': _fact('f1', 'Alice works at Acme Corp.'),
        'f2': _fact('f2', 'Acme Corp is headquartered in Paris.'),
      });
      expect(after.length, before.length);

      File(path).writeAsStringSync('{{{ korup !!!');
      final corrupt = EntityGraphMemory(path: path)..load();
      expect(corrupt.entityCount, 0);
      expect(
        () => corrupt.indexFacts(
          [_fact('f9', 'Zeta Corp hires Yara.')],
        ),
        returnsNormally,
      );
      await dir.delete(recursive: true);
    });

    test('HG-6 cap maxEntities: eviksi deterministik, query tetap aman',
        () {
      final g = EntityGraphMemory(
        path: '/tmp/tiko_hg_cap.json',
        maxEntities: 4,
      );
      final facts = <String, Fact>{};
      for (var i = 0; i < 10; i++) {
        final id = 'f$i';
        facts[id] = _fact(id, 'Ent${i}A Corp partners with Ent${i}B Corp.');
        g.indexFact(facts[id]!);
      }
      expect(g.entityCount, 4,
          reason: 'cap ditegakkan — entitas leksikografis terkecil di-drop');
      expect(
        () => g.search('Ent9A', facts: facts),
        returnsNormally,
      );
    });

    test('HG-7 fakta tidak ada di peta aktif dilewati (bi-temporal F25)',
        () {
      final g = EntityGraphMemory(path: '/tmp/tiko_hg_bt.json');
      final all = {
        'f1': _fact('f1', 'Alice works at Acme Corp.'),
        'f2': _fact('f2', 'Acme Corp was founded in Paris.'),
      };
      g.indexFacts(all.values);
      final hits = g.search('Alice', facts: {'f1': all['f1']!});
      expect(hits.map((h) => h.factId), contains('f1'));
      expect(hits.map((h) => h.factId), isNot(contains('f2')),
          reason: 'fakta kadaluarsa/inaktif tidak bocor ke hasil');
    });

    test('HG-8 removeFact menghapus jejak fakta dari graf', () {
      final g = EntityGraphMemory(path: '/tmp/tiko_hg_rm.json');
      final facts = {
        'f1': _fact('f1', 'Alice works at Acme Corp.'),
        'f2': _fact('f2', 'Acme Corp is headquartered in Paris.'),
      };
      g.indexFacts(facts.values);
      expect(
        g.search('Paris', facts: facts).map((h) => h.factId),
        contains('f2'),
      );
      g.removeFact('f2');
      expect(
        g.search('Paris', facts: facts).map((h) => h.factId),
        isNot(contains('f2')),
      );
    });

    test('HG-9 ko-okurensi berulang memperkuat bobot relasi', () {
      final g = EntityGraphMemory(path: '/tmp/tiko_hg_w.json');
      final facts = {
        'f1': _fact('f1', 'Alice works at Acme Corp.'),
        'f2': _fact('f2', 'Alice leads Acme Corp design team.'),
        'f3': _fact('f3', 'Acme Corp was founded in Paris.'),
        'f4': _fact('f4', 'Bob works at Orbit Inc.'),
        'f5': _fact('f5', 'Orbit Inc was founded in Paris.'),
      };
      g.indexFacts(facts.values);
      final hits = g.search('Alice', facts: facts);
      expect(hits.first.factId, 'f1',
          reason: 'fakta seed terkuat (Alice+Acme berulang) menduduki puncak');
      final parisFacts =
          hits.where((h) => h.factId == 'f3' || h.factId == 'f5').toList();
      expect(parisFacts.length, 2,
          reason: 'kedua fakta Paris terjangkau multi-hop');
      final f3 = parisFacts.firstWhere((h) => h.factId == 'f3');
      final f5 = parisFacts.firstWhere((h) => h.factId == 'f5');
      expect(f3.score, greaterThan(f5.score),
          reason: 'relasi Alice-Acme-Paris lebih kuat dari jalur Bob');
    });
  });
}
