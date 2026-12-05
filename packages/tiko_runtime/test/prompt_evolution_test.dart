import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

GoldenTask task(String id, String input, {double weight = 1.0}) => GoldenTask(
      id: id,
      input: input,
      answerContains: [id],
      weight: weight,
    );

/// Evaluator deterministic: task pass bila input mengandung 'BAIK' —
/// dipakai untuk mengontrol incumbent vs kandidat secara pasti.
PromptVariantEvaluator evaluatorWhere(bool Function(String input) f) =>
    (tasks, guideline) async => [
          for (final t in tasks)
            GoldenResult(
              taskId: t.id,
              passed: f(t.input),
              score: f(t.input) ? 1 : 0,
            ),
        ];

void main() {
  group('PromptEvolutionEngine (fase 50 — GEPA-style)', () {
    test('EVOLVE-1: kandidat lebih baik → promote + guideline aktif + ledger',
        () async {
      final engine = PromptEvolutionEngine(
        config: const PromptEvolutionConfig(enabled: true, repeats: 1),
      );
      final report = await engine.runCycle(
        focus: 'jawaban database',
        tasks: [task('t1', 'BAIK t1'), task('t2', 'BAIK t2')],
        failureSummary: '- t1 gagal, t2 gagal',
        reflect: (_) async => 'Selalu sebutkan ID baris pada jawaban database.',
        evaluate: evaluatorWhere((input) => input.contains('PANDUAN')),
      );
      expect(report.ok, isTrue);
      expect(report.verdict, 'promote');
      expect(engine.activeGuideline, contains('database'));
      expect(engine.ledger.single.verdict, 'promote');
      expect(engine.bestEntry!.candidateRate, 1.0);
      expect(report.guideline, isNotNull);
    });

    test('EVOLVE-2: kandidat lebih buruk → keep, incumbent dipertahankan',
        () async {
      final engine = PromptEvolutionEngine(
        config: const PromptEvolutionConfig(enabled: true, repeats: 1),
      )..currentGuideline = 'guideline lama';
      final report = await engine.runCycle(
        focus: 'umum',
        tasks: [task('t1', 'BAIK t1')],
        reflect: (_) async => 'guideline kandidat buruk',
        evaluate: evaluatorWhere(
          (input) => input.startsWith('BAIK') || input.contains('guideline lama'),
        ),
      );
      expect(report.verdict, 'keep');
      expect(engine.activeGuideline, 'guideline lama');
    });

    test('EVOLVE-3: refleksi gagal/invalid → report error, tidak throw',
        () async {
      final engine = PromptEvolutionEngine(
        config: const PromptEvolutionConfig(enabled: true),
      );
      final report = await engine.runCycle(
        focus: 'umum',
        tasks: [task('t1', 'BAIK t1')],
        reflect: (_) async => null,
        evaluate: evaluatorWhere((_) => false),
      );
      expect(report.ok, isFalse);
      expect(report.verdict, 'error');
    });

    test('EVOLVE-4: tanpa tugas golden → inconclusive (fail-closed)',
        () async {
      final engine = PromptEvolutionEngine(
        config: const PromptEvolutionConfig(enabled: true),
      );
      final report = await engine.runCycle(
        focus: 'umum',
        tasks: const [],
        reflect: (_) async => 'apa pun',
        evaluate: evaluatorWhere((_) => false),
      );
      expect(report.ok, isFalse);
      expect(report.verdict, 'inconclusive');
    });

    test('EVOLVE-5: guideline kandidat dipotong ke maxGuidelineChars',
        () async {
      final engine = PromptEvolutionEngine(
        config: const PromptEvolutionConfig(
          enabled: true,
          repeats: 1,
          maxGuidelineChars: 150,
        ),
      );
      final report = await engine.runCycle(
        focus: 'umum',
        tasks: [task('t1', 'BAIK t1')],
        reflect: (_) async => 'x' * 500,
        evaluate: evaluatorWhere((input) => input.contains('PANDUAN')),
      );
      expect(report.verdict, 'promote');
      expect(engine.activeGuideline.length, 150);
    });

    test('EVOLVE-6: persist + load roundtrip', () async {
      final path =
          '${Directory.systemTemp.createTempSync('tiko_pe_').path}/pe.json';
      final engine = PromptEvolutionEngine(
        config: const PromptEvolutionConfig(enabled: true, repeats: 1),
        persistPath: path,
      );
      await engine.runCycle(
        focus: 'fokus a',
        tasks: [task('t1', 'BAIK t1')],
        reflect: (_) async => 'guideline terbaik',
        evaluate: evaluatorWhere((input) => input.contains('PANDUAN')),
      );
      final second = PromptEvolutionEngine(
        config: const PromptEvolutionConfig(enabled: true),
        persistPath: path,
      );
      expect(second.activeGuideline, 'guideline terbaik');
      expect(second.ledger, hasLength(1));
    });

    test('EVOLVE-7: ledger dibatasi maxLedgerEntries', () async {
      final engine = PromptEvolutionEngine(
        config: const PromptEvolutionConfig(
          enabled: true,
          repeats: 1,
          maxLedgerEntries: 5,
        ),
      );
      for (var i = 0; i < 7; i++) {
        await engine.runCycle(
          focus: 'f$i',
          tasks: [task('t1', 'BAIK t1')],
          reflect: (_) async => 'g$i',
          evaluate: evaluatorWhere((input) => input.contains('PANDUAN')),
        );
      }
      expect(engine.ledger, hasLength(5));
      expect(engine.ledger.first.focus, 'f2');
    });
  });
}
