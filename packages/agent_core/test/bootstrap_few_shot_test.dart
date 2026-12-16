import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  // Host scorer/call realistis: prompt terkompilasi berisi demo, jawaban
  // diambil dari baris `Input: <kasus>` terakhir (urutan optimize()).
  String extractLastInput(String prompt) {
    final m = RegExp('Input: (.+)\$').allMatches(prompt).toList();
    return m.isEmpty ? prompt : m.last.group(1)!;
  }

  group('BootstrapFewShot (docs/103)', () {
    test('demo dipilih dari kasus yang lolos threshold', () async {
      const cases = [
        FewShotCase(input: 'a', reference: 'a'),
        FewShotCase(input: 'b', reference: 'b'),
        FewShotCase(input: 'c', reference: 'c'),
      ];
      final optimizer = const BootstrapFewShot(
        config: BootstrapFewShotConfig(maxDemos: 2, demoThreshold: 0.8),
      );
      final result = await optimizer.optimize(
        cases: cases,
        call: (prompt) async => extractLastInput(prompt),
        score: (c, output) => output == c.reference ? 1.0 : 0.0,
      );
      expect(result.demos.length, 2);
      expect(result.baselineScore, 1.0);
      expect(result.optimizedScore, 1.0);
      expect(result.optimizedPrompt, contains('Input: a'));
      expect(result.optimizedPrompt, contains('Output: a'));
    });

    test('re-run dengan demo memperbaiki kasus yang gagal di baseline',
        () async {
      const cases = [
        FewShotCase(input: 'a', reference: 'a'),
        FewShotCase(input: 'b', reference: 'b'),
        FewShotCase(input: 'c', reference: 'C'),
      ];
      String lastInput(String prompt) {
        final matches =
            RegExp('Input: (.+)\$').allMatches(prompt).toList();
        return matches.isEmpty ? '' : matches.last.group(1)!;
      }

      final result = await const BootstrapFewShot(
        config: BootstrapFewShotConfig(maxDemos: 3, demoThreshold: 0.8),
      ).optimize(
        cases: cases,
        call: (prompt) async => prompt.contains('Input: ')
            ? (lastInput(prompt) == 'c' ? 'C' : lastInput(prompt))
            : prompt,
        score: (c, output) => output == c.reference ? 1.0 : 0.0,
      );
      expect(result.demos.length, 2);
      expect(result.improved, isTrue);
      expect(result.optimizedScore, greaterThan(result.baselineScore));
    });

    test('format prompt terkompilasi: instruksi + demo Input/Output', () async {
      const cases = [FewShotCase(input: 'q1', reference: 'r1')];
      final result = await const BootstrapFewShot(
        config: BootstrapFewShotConfig(
          instruction: 'JAWAB RINGKAS',
          maxDemos: 1,
          demoThreshold: 0.8,
        ),
      ).optimize(
        cases: cases,
        call: (prompt) async => 'r1',
        score: (c, output) =>
            output.trim() == c.reference ? 1.0 : 0.0,
      );
      expect(result.optimizedPrompt, startsWith('JAWAB RINGKAS'));
      expect(result.optimizedPrompt, contains('Input: q1'));
      expect(result.optimizedPrompt, contains('Output: r1'));
    });

    test('fail-open: tanpa kandidat demo → optimized = baseline', () async {
      const cases = [FewShotCase(input: 'a', reference: 'x')];
      final result = await const BootstrapFewShot().optimize(
        cases: cases,
        call: (prompt) async => 'tidak cocok',
        score: (c, output) => 0.0,
      );
      expect(result.demos, isEmpty);
      expect(result.improved, isFalse);
      expect(result.optimizedScore, result.baselineScore);
    });

    test('kasus kosong fail-open dengan skor nol', () async {
      final result = await const BootstrapFewShot().optimize(
        cases: [],
        call: (prompt) async => prompt,
        score: (c, output) => 1.0,
      );
      expect(result.baselineScore, 0);
      expect(result.optimizedScore, 0);
      expect(result.improved, isFalse);
    });

    test('tie-break deterministik: skor sama → urutan indeks', () async {
      const cases = [
        FewShotCase(input: 'pertama', reference: 'x'),
        FewShotCase(input: 'kedua', reference: 'x'),
      ];
      final result = await const BootstrapFewShot(
        config: BootstrapFewShotConfig(maxDemos: 1, demoThreshold: 0.8),
      ).optimize(
        cases: cases,
        call: (prompt) async => 'x',
        score: (c, output) => 1.0,
      );
      expect(result.demos.single.input.input, 'pertama');
    });

    test('demos dibatasi maxDemos', () async {
      const cases = [
        FewShotCase(input: '1', reference: 'x'),
        FewShotCase(input: '2', reference: 'x'),
        FewShotCase(input: '3', reference: 'x'),
        FewShotCase(input: '4', reference: 'x'),
      ];
      final result = await const BootstrapFewShot(
        config: BootstrapFewShotConfig(maxDemos: 3, demoThreshold: 0.8),
      ).optimize(
        cases: cases,
        call: (prompt) async => 'x',
        score: (c, output) => 1.0,
      );
      expect(result.demos.length, 3);
    });
  });
}
