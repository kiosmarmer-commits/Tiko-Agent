import 'package:agent_memory/agent_memory.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime.utc(2026, 1, 15, 10, 0, 0);

  LayeredMemory memoryWith(List<(String, double, List<String>)> entries) {
    final memory = LayeredMemory();
    for (final (id, importance, tags) in entries) {
      memory.add(
        MemoryLayerType.semantic,
        'isi entri $id untuk pengujian value density',
        importance: importance,
        tags: tags,
        id: id,
        now: now,
      );
    }
    return memory;
  }

  group('ValueDensityLedger (S8)', () {
    test('usefulness tanpa sampel = netral 0.5 (tidak jadi kandidat evict)', () {
      final ledger = ValueDensityLedger();
      expect(ledger.usefulness('tak-ada'), 0.5);
      expect(ledger.hasEnoughSamples('tak-ada'), isFalse);

      final memory = memoryWith([('a', 0.5, const [])]);
      final report = ledger.evictPass(memory, now: now);
      expect(report.evicted, 0);
      expect(report.pointers, 0);
      expect(memory.length, 1);
    });

    test('usefulness mengikuti shrinkage Laplace (succ+1)/(n+2)', () {
      final ledger = ValueDensityLedger();
      ledger.feedback(surfaced: {'x'}, success: true);
      ledger.feedback(surfaced: {'x'}, success: true);
      ledger.feedback(surfaced: {'x'}, success: false);
      expect(ledger.hasEnoughSamples('x'), isTrue);
      expect(ledger.usefulness('x'), closeTo(3 / 5, 1e-9));

      ledger.feedback(surfaced: {'y'}, success: false);
      ledger.feedback(surfaced: {'y'}, success: false);
      ledger.feedback(surfaced: {'y'}, success: false);
      expect(ledger.usefulness('y'), closeTo(1 / 5, 1e-9));
    });

    test('feedback mengabaikan id kosong', () {
      final ledger = ValueDensityLedger();
      for (var i = 0; i < 3; i++) {
        ledger.feedback(surfaced: {'', 'ok'}, success: true);
      }
      expect(ledger.hasEnoughSamples(''), isFalse);
      expect(ledger.hasEnoughSamples('ok'), isTrue);
    });

    test('evictPass menghapus entri buruk dan menjaga entri baik', () {
      final ledger = ValueDensityLedger();
      for (var i = 0; i < 3; i++) {
        ledger.feedback(surfaced: {'buruk'}, success: false);
      }
      for (var i = 0; i < 3; i++) {
        ledger.feedback(surfaced: {'baik'}, success: true);
      }
      final memory =
          memoryWith([('buruk', 0.5, const []), ('baik', 0.5, const [])]);

      final report = ledger.evictPass(memory, now: now);
      expect(report.evicted, 1);
      expect(report.pointers, 0);
      expect(memory.get('buruk'), isNull);
      expect(memory.get('baik'), isNotNull);
    });

    test('entri krusial (importance >= 0.8) diganti pointer, bukan dihapus', () {
      final ledger = ValueDensityLedger();
      for (var i = 0; i < 3; i++) {
        ledger.feedback(surfaced: {'krusial'}, success: false);
      }
      final memory = memoryWith([('krusial', 0.9, const [])]);

      final report = ledger.evictPass(memory, now: now);
      expect(report.pointers, 1);
      expect(report.evicted, 0);
      expect(memory.get('krusial'), isNull);
      final pointer = memory.get('krusial:vd_pointer');
      expect(pointer, isNotNull);
      expect(pointer!.text, contains('[POINTER]'));
      expect(pointer.text, contains('krusial'));
      expect(pointer.tags, contains('value_density_pointer'));
    });

    test('entri krusial via tag `crucial` juga diganti pointer', () {
      final ledger = ValueDensityLedger();
      for (var i = 0; i < 3; i++) {
        ledger.feedback(surfaced: {'penting'}, success: false);
      }
      final memory = memoryWith([('penting', 0.5, const ['crucial'])]);

      final report = ledger.evictPass(memory, now: now);
      expect(report.pointers, 1);
      expect(memory.get('penting:vd_pointer'), isNotNull);
    });

    test('cap maxEvictPerPass: eviksi bertahap, tidak pernah massal', () {
      final ledger = ValueDensityLedger(maxEvictPerPass: 2);
      final ids = List.generate(5, (i) => 'e$i');
      for (var i = 0; i < 3; i++) {
        ledger.feedback(surfaced: ids.toSet(), success: false);
      }
      final memory = memoryWith([
        for (final id in ids) (id, 0.5, const <String>[]),
      ]);

      final report = ledger.evictPass(memory, now: now);
      expect(report.evicted + report.pointers, 2);
      expect(memory.length, 3);

      final report2 = ledger.evictPass(memory, now: now);
      expect(report2.evicted + report2.pointers, 2);
      expect(memory.length, 1);
    });

    test('entri dengan sampel di bawah minSamples tidak disentuh', () {
      final ledger = ValueDensityLedger();
      ledger.feedback(surfaced: {'baru'}, success: false);
      ledger.feedback(surfaced: {'baru'}, success: false);
      final memory = memoryWith([('baru', 0.5, const [])]);

      final report = ledger.evictPass(memory, now: now);
      expect(report.evicted, 0);
      expect(memory.get('baru'), isNotNull);
    });

    test('report toJson membawa evicted dan pointers', () {
      const report = ValueDensityReport(evicted: 2, pointers: 1);
      expect(report.toJson(), {'evicted': 2, 'pointers': 1});
    });
  });
}
