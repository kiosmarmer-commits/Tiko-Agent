import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

/// R1 plan-execute (docs/26 §3): helper murni — parse rencana
/// `N. langkah :: kriteria`, prompt langkah/verifikasi, laporan akhir.
void main() {
  test('parsePlanExecuteSteps: format `N. teks :: kriteria`', () {
    final steps = parsePlanExecuteSteps('''
Berikut rencananya:
1. Buat file config :: file ada dan parse valid
2) Jalankan tes :: semua tes hijau
teks pembatas diabaikan
3. Ringkas hasil
''', maxSteps: 6);
    expect(steps.length, 3);
    expect(steps[0].index, 1);
    expect(steps[0].text, 'Buat file config');
    expect(steps[0].criteria, 'file ada dan parse valid');
    expect(steps[1].text, 'Jalankan tes');
    expect(steps[1].criteria, 'semua tes hijau');
    expect(steps[2].criteria, isNull);
  });

  test('parsePlanExecuteSteps: cap maxSteps', () {
    final steps = parsePlanExecuteSteps('''
1. a
2. b
3. c
4. d
''', maxSteps: 2);
    expect(steps.length, 2);
  });

  test('parsePlanExecuteSteps: jawaban tanpa langkah valid -> kosong', () {
    expect(
      parsePlanExecuteSteps('Maaf, saya tidak paham.', maxSteps: 6),
      isEmpty,
    );
  });

  test('buildPlanExecuteStepPrompt: memuat tujuan, kriteria, dan retry note',
      () {
    final step = const PlanStep(index: 2, text: 'Jalankan tes', criteria: 'hijau');
    final p = buildPlanExecuteStepPrompt(
      goal: 'deploy app',
      step: step,
      total: 3,
    );
    expect(p, contains('deploy app'));
    expect(p, contains('Langkah 2/3'));
    expect(p, contains('Jalankan tes'));
    expect(p, contains('Kriteria penerimaan: hijau'));
    expect(p, isNot(contains('CATATAN')));
    final retry = buildPlanExecuteStepPrompt(
      goal: 'deploy app',
      step: step,
      total: 3,
      priorFailure: 'exit code 1',
    );
    expect(retry, contains('CATATAN'));
    expect(retry, contains('exit code 1'));
  });

  test('buildPlanExecuteVerifyPrompt: status langkah termasuk skipped', () {
    final p = buildPlanExecuteVerifyPrompt(
      goal: 'tujuan-x',
      outcomes: const [
        PlanStepOutcome(
          step: PlanStep(index: 1, text: 'satu'),
          done: true,
          skipped: false,
        ),
        PlanStepOutcome(
          step: PlanStep(index: 2, text: 'dua'),
          done: false,
          skipped: true,
        ),
      ],
    );
    expect(p, contains('tujuan-x'));
    expect(p, contains('- [x] 1. satu'));
    expect(p, contains('- [ ] 2. dua (dilompati)'));
  });

  test('buildPlanExecuteReport: ringkasan jujur + verifikasi', () {
    final report = buildPlanExecuteReport(
      goal: 'tujuan-x',
      outcomes: const [
        PlanStepOutcome(
          step: PlanStep(index: 1, text: 'satu', criteria: 'k1'),
          done: true,
          skipped: false,
          notes: 'baris pertama\nbaris kedua',
        ),
        PlanStepOutcome(
          step: PlanStep(index: 2, text: 'dua'),
          done: false,
          skipped: true,
        ),
      ],
      verification: 'Gap: langkah 2 belum tuntas.',
    );
    expect(report, contains('## Rencana selesai: tujuan-x'));
    expect(report, contains('- [x] 1. satu — *kriteria: k1*'));
    expect(report, contains('(dilompati setelah retry gagal)'));
    expect(report, contains('baris pertama'));
    expect(report, contains('1/2 langkah selesai'));
    expect(report, contains('### Verifikasi akhir'));
    expect(report, contains('Gap: langkah 2 belum tuntas.'));
  });

  test('buildPlanExecuteReport: verifikasi kosong -> placeholder', () {
    final report = buildPlanExecuteReport(
      goal: 'g',
      outcomes: const [],
      verification: '   ',
    );
    expect(report, contains('(tidak tersedia)'));
  });
}
