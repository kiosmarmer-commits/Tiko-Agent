import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

/// Fase 55 — deliberasi berbudget (docs/33 item #4). Kontrak deterministik
/// `DeliberationPolicy.decide` + util skala effort + tekanan kredit.
void main() {
  group('pressureOf', () {
    test('limit 0 → null (tanpa data tekanan, fail-closed netral)', () {
      expect(DeliberationPolicy.pressureOf(dailyLimitUsd: 0, spentToday: 5),
          isNull);
    });

    test('rasio dihitung dan di-clamp ke [0,1]', () {
      expect(DeliberationPolicy.pressureOf(dailyLimitUsd: 10, spentToday: 5),
          0.5);
      expect(DeliberationPolicy.pressureOf(dailyLimitUsd: 10, spentToday: 25),
          1.0);
    });
  });

  group('skala effort', () {
    test('normalizeEffort menolak nilai tak dikenal', () {
      expect(DeliberationPolicy.normalizeEffort('high'), 'high');
      expect(DeliberationPolicy.normalizeEffort('HIGH '), 'high');
      expect(DeliberationPolicy.normalizeEffort('maksimal'), isNull);
      expect(DeliberationPolicy.normalizeEffort(null), isNull);
    });

    test('clampEffort memangkas ke maksimum', () {
      expect(DeliberationPolicy.clampEffort('ultra', 'low'), 'low');
      expect(DeliberationPolicy.clampEffort('medium', 'low'), 'low');
      expect(DeliberationPolicy.clampEffort('low', 'low'), 'low');
      expect(DeliberationPolicy.clampEffort('none', 'low'), 'none');
      expect(DeliberationPolicy.clampEffort(null, 'low'), isNull);
    });
  });

  group('decide — tanpa tekanan (limit 0)', () {
    test('netral: tidak ada upgrade walau mode deep', () {
      final d = DeliberationPolicy.decide(
        mode: TaskMode.deepReasoning,
        pressure: null,
      );
      expect(d.effort, isNull);
      expect(d.downgraded, isFalse);
      expect(d.deepPreferred, isTrue);
    });

    test('netral: mode refleks', () {
      final d = DeliberationPolicy.decide(
        mode: TaskMode.fast,
        pressure: null,
      );
      expect(d.effort, isNull);
      expect(d.deepPreferred, isFalse);
    });
  });

  group('decide — tekanan kritikal (>= 0.9)', () {
    test('mode deep diturunkan ke refleks, effort di-clamp low', () {
      final d = DeliberationPolicy.decide(
        mode: TaskMode.research,
        pressure: 0.95,
      );
      expect(d.effort, 'low');
      expect(d.downgraded, isTrue);
      expect(d.deepPreferred, isFalse);
    });

    test('base effort high di-clamp low (mode refleks, downgrade tercatat)',
        () {
      final d = DeliberationPolicy.decide(
        mode: TaskMode.coding,
        pressure: 0.9,
        baseEffort: 'high',
      );
      expect(d.effort, 'low');
      expect(d.downgraded, isTrue);
    });

    test("base 'none' tidak dinaikkan", () {
      final d = DeliberationPolicy.decide(
        mode: TaskMode.coding,
        pressure: 0.9,
        baseEffort: 'none',
      );
      expect(d.effort, isNull);
      expect(d.downgraded, isFalse);
    });

    test('base sudah low → tanpa perubahan', () {
      final d = DeliberationPolicy.decide(
        mode: TaskMode.tool,
        pressure: 0.99,
        baseEffort: 'low',
      );
      expect(d.effort, isNull);
      expect(d.downgraded, isFalse);
    });
  });

  group('decide — tekanan tinggi (0.7–0.89)', () {
    test('upgrade ditahan, tanpa downgrade', () {
      final d = DeliberationPolicy.decide(
        mode: TaskMode.deepReasoning,
        pressure: 0.8,
        baseEffort: 'high',
      );
      expect(d.effort, isNull);
      expect(d.downgraded, isFalse);
      expect(d.deepPreferred, isTrue);
    });

    test('mode refleks → tanpa perubahan', () {
      final d = DeliberationPolicy.decide(
        mode: TaskMode.knowledge,
        pressure: 0.75,
      );
      expect(d.effort, isNull);
      expect(d.downgraded, isFalse);
    });
  });

  group('decide — tekanan longgar (< 0.7)', () {
    test('mode deep tanpa effort eksplisit naik ke high', () {
      final d = DeliberationPolicy.decide(
        mode: TaskMode.research,
        pressure: 0.2,
      );
      expect(d.effort, 'high');
      expect(d.downgraded, isFalse);
      expect(d.deepPreferred, isTrue);
    });

    test('effort eksplisit user dipertahankan', () {
      final d = DeliberationPolicy.decide(
        mode: TaskMode.deepReasoning,
        pressure: 0.2,
        baseEffort: 'medium',
      );
      expect(d.effort, isNull);
      expect(d.downgraded, isFalse);
      expect(d.deepPreferred, isTrue);
    });

    test('mode refleks → tanpa perubahan', () {
      final d = DeliberationPolicy.decide(
        mode: TaskMode.plan,
        pressure: 0.1,
        baseEffort: 'high',
      );
      expect(d.effort, isNull);
      expect(d.downgraded, isFalse);
      expect(d.deepPreferred, isFalse);
    });
  });
}
