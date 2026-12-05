import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// Fase 51 — S2 kontrak subgoal (docs/33 §3): verifikasi mesin kriteria
/// `file_ada` / `output_cocok` / `test_lulus` di jalur plan-execute.
void main() {
  late Directory base;
  setUp(() {
    base = Directory.systemTemp.createTempSync('tiko_subgoal_');
  });
  tearDown(() {
    base.deleteSync(recursive: true);
  });

  group('parseSubgoalCriterion', () {
    test('SUB-1: bentuk terstruktur dikenali', () {
      final f = parseSubgoalCriterion('file_ada: hasil/laporan.md');
      expect(f, isNotNull);
      expect(f!.kind, SubgoalKind.fileExists);
      expect(f.value, 'hasil/laporan.md');

      final o = parseSubgoalCriterion('output_cocok: LUS\\s+3');
      expect(o, isNotNull);
      expect(o!.kind, SubgoalKind.outputMatches);

      final t = parseSubgoalCriterion('test_lulus: dart test');
      expect(t, isNotNull);
      expect(t!.kind, SubgoalKind.commandPasses);
    });

    test('SUB-2: kriteria bebas / kosong → null (perilaku lama)', () {
      expect(parseSubgoalCriterion(null), isNull);
      expect(parseSubgoalCriterion(''), isNull);
      expect(parseSubgoalCriterion('semua tes hijau'), isNull);
      expect(parseSubgoalCriterion('file_ada:'), isNull);
      expect(
        parseSubgoalCriterion('output_cocok: ${'x' * 300}'),
        isNull,
      );
    });
  });

  group('verifySubgoal', () {
    test('SUB-3: file_ada — ada → verified, tidak ada → failed', () async {
      File('${base.path}/laporan.txt').writeAsStringSync('ok');
      final ok = await verifySubgoal(
        const SubgoalCriterion(
          kind: SubgoalKind.fileExists,
          value: 'laporan.txt',
        ),
        resultText: '',
        workspaceRoot: base.path,
      );
      expect(ok.status, SubgoalStatus.verified);
      final missing = await verifySubgoal(
        const SubgoalCriterion(
          kind: SubgoalKind.fileExists,
          value: 'tidak_ada.txt',
        ),
        resultText: '',
        workspaceRoot: base.path,
      );
      expect(missing.status, SubgoalStatus.failed);
    });

    test('SUB-4: file_ada — path keluar workspace ditolak', () async {
      final verdict = await verifySubgoal(
        const SubgoalCriterion(
          kind: SubgoalKind.fileExists,
          value: '../rahasia.txt',
        ),
        resultText: '',
        workspaceRoot: '${base.path}/ws',
      );
      expect(verdict.status, SubgoalStatus.unverifiable);
    });

    test('SUB-5: output_cocok — match, tidak match, regex invalid', () async {
      final ok = await verifySubgoal(
        const SubgoalCriterion(
          kind: SubgoalKind.outputMatches,
          value: 'LUS\\s+3',
        ),
        resultText: 'Ringkasan: LUS 3 lulus semua.',
        workspaceRoot: base.path,
      );
      expect(ok.status, SubgoalStatus.verified);
      final fail = await verifySubgoal(
        const SubgoalCriterion(
          kind: SubgoalKind.outputMatches,
          value: 'LUS\\s+9',
        ),
        resultText: 'Ringkasan: LUS 3 lulus semua.',
        workspaceRoot: base.path,
      );
      expect(fail.status, SubgoalStatus.failed);
      final invalid = await verifySubgoal(
        const SubgoalCriterion(
          kind: SubgoalKind.outputMatches,
          value: '([tidak valid',
        ),
        resultText: 'apa pun',
        workspaceRoot: base.path,
      );
      expect(invalid.status, SubgoalStatus.unverifiable);
    });

    test('SUB-6: test_lulus — exit 0 verified, gagal failed, '
        'tanpa runner unverifiable, metachar ditolak', () async {
      final ok = await verifySubgoal(
        const SubgoalCriterion(
          kind: SubgoalKind.commandPasses,
          value: 'true',
        ),
        resultText: '',
        workspaceRoot: base.path,
        runCommand: (argv) async => ProcessResult(1, 0, '', ''),
      );
      expect(ok.status, SubgoalStatus.verified);
      final fail = await verifySubgoal(
        const SubgoalCriterion(
          kind: SubgoalKind.commandPasses,
          value: 'false',
        ),
        resultText: '',
        workspaceRoot: base.path,
        runCommand: (argv) async => ProcessResult(1, 1, '', ''),
      );
      expect(fail.status, SubgoalStatus.failed);
      final noRunner = await verifySubgoal(
        const SubgoalCriterion(
          kind: SubgoalKind.commandPasses,
          value: 'true',
        ),
        resultText: '',
        workspaceRoot: base.path,
        runCommand: null,
      );
      expect(noRunner.status, SubgoalStatus.unverifiable);
      final evil = await verifySubgoal(
        const SubgoalCriterion(
          kind: SubgoalKind.commandPasses,
          value: 'rm -rf / ; echo',
        ),
        resultText: '',
        workspaceRoot: base.path,
        runCommand: (argv) async => ProcessResult(1, 0, '', ''),
      );
      expect(evil.status, SubgoalStatus.unverifiable);
    });
  });

  group('report plan-execute', () {
    test('SUB-7: laporan menandai terverifikasi / gagal / bebas', () {
      const step = PlanStep(index: 1, text: 'langkah', criteria: 'x');
      final report = buildPlanExecuteReport(
        goal: 'tujuan',
        outcomes: [
          const PlanStepOutcome(
            step: step,
            done: true,
            skipped: false,
            verified: true,
          ),
          const PlanStepOutcome(
            step: step,
            done: false,
            skipped: true,
            verified: false,
          ),
          const PlanStepOutcome(
            step: PlanStep(index: 3, text: 'bebas', criteria: 'bebas saja'),
            done: true,
            skipped: false,
          ),
        ],
        verification: 'ok',
      );
      expect(report, contains('✓ terverifikasi mesin'));
      expect(report, contains('✗ kriteria gagal'));
      expect(report, contains('kriteria bebas (tidak diverifikasi mesin)'));
    });
  });
}
