import 'dart:io';

import 'package:agent_core/agent_core.dart' show Fact;
import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  group('langextract (docs/103)', () {
    const text =
        'Budi Saragih pergi ke Jakarta. Ia bertemu Ani dengan Ramli; '
        'mereka membahas "Proyek Tiko". Selesai!';

    test('offset grounding valid: substring(start,end) == text', () {
      for (final e in extractGroundedEntities(text)) {
        expect(text.substring(e.start, e.end), e.text);
        expect(text.contains(e.sentence), isTrue);
        expect(e.sentenceId, greaterThanOrEqualTo(0));
      }
    });

    test('entitas kapital beruntun dan nama berkutip terekstrak', () {
      final entities = extractGroundedEntities(text);
      final names = entities.map((e) => e.text).toSet();
      expect(names, containsAll(<String>['Budi Saragih', 'Jakarta', 'Ani']));
      expect(
        names.any((n) => n.contains('Proyek Tiko')),
        isTrue,
      );
    });

    test('kalimat terpecah dengan offset awal valid', () {
      final sentences = groundedSentences(text);
      expect(sentences.length, greaterThanOrEqualTo(3));
      for (final s in sentences) {
        expect(text.substring(s.start, s.start + s.text.length), s.text);
      }
    });

    test('EntityGraphMemory.ingestText mengindeks kalimat >= 2 entitas', () {
      final path =
          '${Directory.systemTemp.path}/langextract_test_'
          '${DateTime.now().microsecondsSinceEpoch}.json';
      final graph = EntityGraphMemory(path: path);
      addTearDown(() {
        final f = File(path);
        if (f.existsSync()) f.deleteSync();
      });
      const corpus =
          'Budi Saragih bertemu Ani Wijaya di Jakarta. '
          'Hujan turun sejak pagi. '
          'Ramli dan Sinta membahas laporan keuangan kantor pusat.';
      final indexed = graph.ingestText(corpus, source: 'korpus');
      expect(indexed, 2);
      final facts = <String, Fact>{
        for (final s in groundedSentences(corpus))
          'korpus#${s.id}': Fact(id: 'korpus#${s.id}', text: s.text),
      };
      final hits = graph.search('Budi Saragih', facts: facts, topK: 3);
      expect(hits, isNotEmpty);
    });

    test('ingestText idempoten per source (id fakta sama)', () {
      final path =
          '${Directory.systemTemp.path}/langextract_test2_'
          '${DateTime.now().microsecondsSinceEpoch}.json';
      final graph = EntityGraphMemory(path: path);
      addTearDown(() {
        final f = File(path);
        if (f.existsSync()) f.deleteSync();
      });
      const corpus = 'Ani Wijaya dan Ramli Saputra menandatangani kontrak.';
      final first = graph.ingestText(corpus, source: 'kontrak');
      final second = graph.ingestText(corpus, source: 'kontrak');
      expect(first, 1);
      expect(second, 1);
    });
  });
}
