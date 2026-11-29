import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// P1.3 lanjutan (Fase A.4): bukti proses verifikasi riil (exit code
/// lint/test, ringkasan git diff) dipakai critic untuk menilai klaim
/// sukses — bukan lagi hanya keberadaan file.
void main() {
  final dir = Directory.systemTemp.createTempSync('critic_evidence_');
  File('${dir.path}/main.dart').writeAsStringSync('void main() {}\n');

  Future<ClaimCriticReport> review(String answer,
          {ClaimEvidence? evidence}) =>
      const FinalClaimCritic().review(
        answer: answer,
        workspaceRoot: dir.path,
        evidence: evidence,
      );

  test('CRITIC-EVID-1: klaim semua test lulus + exit code test 0 → verified',
      () async {
    final report = await review(
      'Semua test lulus dan sudah selesai.',
      evidence: const ClaimEvidence(testExitCode: 0),
    );
    final finding =
        report.findings.firstWhere((f) => f.kind == 'success_assertion');
    expect(finding.verdict, 'verified');
    expect(finding.detail, contains('exit code test'));
  });

  test('CRITIC-EVID-2: exit code test gagal → unverified dengan alasan konkret',
      () async {
    final report = await review(
      'Semua test lulus.',
      evidence: const ClaimEvidence(testExitCode: 2),
    );
    final finding = report.flagged.first;
    expect(finding.kind, 'success_assertion');
    expect(finding.verdict, 'unverified');
    expect(finding.detail, contains('exit code test terakhir = 2'));
  });

  test('CRITIC-EVID-3: klaim sukses umum + lint exit 0 → verified', () async {
    final report = await review(
      'Semua bug sudah diperbaiki.',
      evidence: const ClaimEvidence(lintExitCode: 0),
    );
    final finding =
        report.findings.firstWhere((f) => f.kind == 'success_assertion');
    expect(finding.verdict, 'verified');
    expect(finding.detail, contains('lint'));
  });

  test('CRITIC-EVID-4: tanpa bukti → perilaku lama (unverified)', () async {
    final report = await review('Sudah selesai dan berhasil.');
    expect(report.flagged.single.kind, 'success_assertion');
    expect(
        report.flagged.single.detail, contains('tanpa bukti file/verifikasi'));
  });

  test('CRITIC-EVID-5: git diff saja tidak pernah memverifikasi klaim',
      () async {
    final report = await review(
      'Sudah selesai.',
      evidence: const ClaimEvidence(gitDiffSummary: '2 files changed'),
    );
    expect(report.flagged.single.verdict, 'unverified');
    expect(report.flagged.single.detail, contains('2 files changed'));
  });

  test('CRITIC-EVID-6: evidenceCollector dipakai bila evidence param null',
      () async {
    var called = 0;
    final critic = FinalClaimCritic(
      evidenceCollector: () async {
        called++;
        return const ClaimEvidence(testExitCode: 0);
      },
    );
    final report = await critic.review(
      answer: 'Semua test lulus.',
      workspaceRoot: dir.path,
    );
    expect(called, 1);
    expect(report.flagged, isEmpty);
  });

  test('CRITIC-EVID-7: collector gagal → fail-open tanpa bukti', () async {
    final critic = FinalClaimCritic(
      evidenceCollector: () async => throw StateError('git hilang'),
    );
    final report = await critic.review(
      answer: 'Semua test lulus.',
      workspaceRoot: dir.path,
    );
    expect(report.flagged.single.verdict, 'unverified');
  });
}
