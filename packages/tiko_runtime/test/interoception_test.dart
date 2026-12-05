import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// Fase 51 — S1 interoception (docs/33 §3): baris status budget di system
/// prompt; pelacak kegagalan tool berurutan per sesi.
void main() {
  group('formatInteroceptionLine', () {
    test('INT-1: lengkap — iterasi + kredit berlimit + kegagalan', () {
      final line = formatInteroceptionLine(
        maxIterations: 12,
        spentUsd: 0.42,
        remainingUsd: 4.58,
        consecutiveFailures: 2,
      );
      expect(line, contains('[STATUS AGENT]'));
      expect(line, contains('iterasi maks turn ini: 12'));
      expect(line, contains(r'kredit hari ini: $0.42 dari $5.00'));
      expect(line, contains(r'(sisa $4.58)'));
      expect(line, contains('kegagalan tool berurutan: 2'));
    });

    test('INT-2: tanpa limit — kredit tampil sebagai terpakai saja', () {
      final line = formatInteroceptionLine(
        maxIterations: 8,
        spentUsd: 1.25,
        remainingUsd: null,
        consecutiveFailures: 0,
      );
      expect(line, contains(r'kredit terpakai hari ini: $1.25'));
      expect(line, contains('tanpa limit'));
      expect(line, isNot(contains('kegagalan tool')));
    });

    test('INT-3: tanpa komponen — string kosong', () {
      final line = formatInteroceptionLine(
        maxIterations: 0,
        spentUsd: 0,
        remainingUsd: null,
        consecutiveFailures: 0,
      );
      expect(line, isEmpty);
    });

    test('INT-4: maxIterations 0 dilewati meski komponen lain ada', () {
      final line = formatInteroceptionLine(
        maxIterations: 0,
        spentUsd: 0.5,
        remainingUsd: 1.5,
        consecutiveFailures: 1,
      );
      expect(line, isNot(contains('iterasi maks')));
      expect(line, contains('kegagalan tool berurutan: 1'));
    });
  });

  group('ConsecutiveToolFailures', () {
    test('INT-5: naik saat error, reset saat sukses, per sesi terpisah', () {
      final tracker = ConsecutiveToolFailures();
      tracker.observe('s1', true);
      tracker.observe('s1', true);
      tracker.observe('s1', false);
      expect(tracker.forSession('s1'), 0);
      tracker.observe('s1', true);
      tracker.observe('s1', true);
      expect(tracker.forSession('s1'), 2);
      tracker.observe('s2', true);
      expect(tracker.forSession('s2'), 1);
      expect(tracker.forSession('s1'), 2);
      expect(tracker.forSession('tidak-ada'), 0);
    });

    test('INT-6: cap jumlah sesi terlacak, never-raises', () {
      final tracker = ConsecutiveToolFailures();
      for (var i = 0; i < 300; i++) {
        tracker.observe('s$i', true);
      }
      expect(tracker.forSession('s299'), 1);
      expect(tracker.forSession('s0'), 0);
      tracker.observe('', true);
      expect(tracker.forSession(''), 0);
    });
  });
}
