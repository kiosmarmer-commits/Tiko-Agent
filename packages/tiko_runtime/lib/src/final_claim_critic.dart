import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';

/// Fase 46 — CRITIC universal final-claim gate: heuristik deterministik yang
/// memeriksa klaim pada jawaban final turn sebelum diserahkan ke user.
///
/// Konvensi repo:
/// - Deterministik-first: verifikasi file path langsung terhadap workspace;
///   klaim sukses tanpa bukti verifikasi ditandai jujur.
/// - P1.3 (audit 2026-11-29): critic adalah **disclosure helper**, bukan
///   oracle kebenaran — verdict `verified` berarti "bukti deterministik
///   ditemukan" (mis. file ada), BUKAN bukti build/test lulus atau klaim
///   semantik valid.
/// - P1.3 lanjutan (Fase A.4): bukti proses verifikasi riil kini didukung
///   via [ClaimEvidence] — exit code lint/test dan ringkasan `git diff` —
///   dikumpulkan host melalui [FinalClaimCritic.evidenceCollector] atau
///   diteruskan langsung ke [FinalClaimCritic.review]. Klaim sukses baru
///   `verified` bila exit code verifikasi = 0 (bukti proses — bukan
///   jaminan semantik penuh).
/// - Mode `llm` opsional (berbiaya) via callback judge terinjeksi.
/// - Event telemetri bebas-konten; tidak pernah me-rethrow.

/// Bukti deterministik dari host (Fase A.4): hasil proses verifikasi yang
/// BENAR-BENAR dijalankan di workspace — exit code riil, bukan asumsi.
class ClaimEvidence {
  const ClaimEvidence({
    this.lintExitCode,
    this.testExitCode,
    this.gitDiffSummary = '',
  });

  /// Exit code analyzer/lint terakhir di workspace (null = tidak dijalankan).
  final int? lintExitCode;

  /// Exit code test runner terakhir di workspace (null = tidak dijalankan).
  final int? testExitCode;

  /// Ringkasan read-only `git diff --stat` (kosong = tidak tersedia/tidak
  /// ada perubahan).
  final String gitDiffSummary;

  bool get hasAny =>
      lintExitCode != null || testExitCode != null || gitDiffSummary.isNotEmpty;

  Map<String, dynamic> toJson() => {
        if (lintExitCode != null) 'lint_exit_code': lintExitCode,
        if (testExitCode != null) 'test_exit_code': testExitCode,
        if (gitDiffSummary.isNotEmpty) 'git_diff_summary': gitDiffSummary,
      };
}

class ClaimFinding {
  const ClaimFinding({
    required this.claim,
    required this.kind,
    required this.verdict,
    this.detail = '',
  });

  final String claim;
  final String kind; // file_path | success_assertion | llm
  final String verdict; // verified | unverified
  final String detail;

  Map<String, dynamic> toJson() => {
        'claim': claim,
        'kind': kind,
        'verdict': verdict,
        if (detail.isNotEmpty) 'detail': detail,
      };
}

class ClaimCriticReport {
  const ClaimCriticReport({
    required this.findings,
    required this.flagged,
  });

  final List<ClaimFinding> findings;

  /// Temuan dengan verdict `unverified`.
  final List<ClaimFinding> flagged;

  bool get ok => flagged.isEmpty;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        'claims_checked': findings.length,
        'flagged': [for (final f in flagged) f.toJson()],
      };

  String toMarkdown() {
    if (ok) {
      return '**Critic review**: ${findings.length} klaim diperiksa — semua '
          'terverifikasi deterministik.';
    }
    final buf = StringBuffer(
        '**Critic review**: ${flagged.length} dari ${findings.length} klaim '
        'TIDAK terverifikasi deterministik — mohon diverifikasi sebelum '
        'dipakai:\n');
    for (final f in flagged.take(5)) {
      buf.writeln('- [${f.kind}] ${f.claim}${f.detail.isEmpty ? '' : ' — ${f.detail}'}');
    }
    if (flagged.length > 5) buf.writeln('- …(+${flagged.length - 5} lagi)');
    return buf.toString();
  }
}

class FinalClaimCritic {
  const FinalClaimCritic({
    this.maxClaims = 16,
    this.maxClaimChars = 240,
    this.judge,
    this.evidenceCollector,
  });

  final int maxClaims;
  final int maxClaimChars;

  /// Mode `llm`: host menyuntikkan LLM auxiliar; balasan diharapkan memuat
  /// baris `VERDICT: pass|fail` + alasan. Null berarti mode deterministik.
  final Future<String?> Function(String prompt)? judge;

  /// P1.3 lanjutan (Fase A.4): kolektor bukti proses verifikasi (mis. host
  /// menjalankan `git diff --stat` read-only di workspace). Gagal kolektor
  /// di-fail-open — review tetap jalan tanpa bukti tambahan.
  final Future<ClaimEvidence?> Function()? evidenceCollector;

  static final RegExp _testsPassClaim = RegExp(
    r'\b(semua (test|tes) lulus|lulus semua|all tests? pass)\b',
    caseSensitive: false,
  );

  static final RegExp _filePath = RegExp(
    r'[A-Za-z0-9_\-./]+\.(dart|md|json|yaml|yml|ts|tsx|js|jsx|py|txt|xml|'
    r'gradle|kt|java|go|rs|sh|toml|lock|html|css)',
    caseSensitive: false,
  );

  static final RegExp _successAssert = RegExp(
    r'\b(berhasil|sudah (selesai|diperbaiki|dihapus|dibuat|ditambahkan)|'
    r'lulus semua|semua (test|tes) lulus|all tests? pass|fixed|terverifikasi|'
    r'sudah (lulus|fix))\b',
    caseSensitive: false,
  );

  /// Potongan kalimat klaim — split pragmatis pada akhir kalimat.
  static List<String> _sentences(String text) {
    final cleaned = text.replaceAll('```', ' ');
    return cleaned
        .split(RegExp(r'(?<=[.!?])\s+|\n'))
        .map((s) => s.trim())
        .where((s) => s.length >= 8)
        .toList();
  }

  /// Review jawaban final. Tidak pernah throw.
  Future<ClaimCriticReport> review({
    required String answer,
    required String workspaceRoot,
    ClaimEvidence? evidence,
  }) async {
    final ev = evidence ?? await _collectEvidence();
    final findings = <ClaimFinding>[];
    final flagged = <ClaimFinding>[];
    void add(ClaimFinding f) {
      if (findings.length >= maxClaims) return;
      final claim = f.claim.length > maxClaimChars
          ? '${f.claim.substring(0, maxClaimChars)}…'
          : f.claim;
      final trimmed = ClaimFinding(
        claim: claim,
        kind: f.kind,
        verdict: f.verdict,
        detail: f.detail,
      );
      findings.add(trimmed);
      if (trimmed.verdict == 'unverified') flagged.add(trimmed);
    }

    for (final sentence in _sentences(answer)) {
      final paths = _filePath.allMatches(sentence)
          .map((m) => m.group(0)!)
          .toSet()
          .toList();
      var anyPathVerified = false;
      for (final path in paths.take(4)) {
        var verified = false;
        try {
          final resolved = PathSafety.resolveInRoot(workspaceRoot, path);
          verified = resolved != null && File(resolved).existsSync();
        } catch (_) {
          verified = false;
        }
        if (verified) {
          anyPathVerified = true;
          add(ClaimFinding(
            claim: sentence,
            kind: 'file_path',
            verdict: 'verified',
            detail: '$path ada di workspace '
                '(keberadaan file — bukan bukti build/test lulus)',
          ));
        } else {
          add(ClaimFinding(
            claim: sentence,
            kind: 'file_path',
            verdict: 'unverified',
            detail: 'path $path tidak ditemukan/di luar workspace',
          ));
        }
      }
      if (paths.isEmpty && _successAssert.hasMatch(sentence)) {
        final evidenceVerdict = _evidenceVerdict(sentence, ev);
        if (evidenceVerdict != null) {
          add(evidenceVerdict);
        } else {
          add(ClaimFinding(
            claim: sentence,
            kind: 'success_assertion',
            verdict: 'unverified',
            detail: _noEvidenceDetail(ev),
          ));
        }
      } else if (anyPathVerified && _successAssert.hasMatch(sentence)) {
        add(ClaimFinding(
          claim: sentence,
          kind: 'success_assertion',
          verdict: 'verified',
          detail: 'didukung file yang ada di workspace '
              '(keberadaan file — bukan bukti build/test lulus)',
        ));
      }
    }

    final judgeFn = judge;
    if (judgeFn != null && flagged.isNotEmpty) {
      final flaggedText = flagged
          .map((f) => '- ${f.claim}')
          .join('\n')
          .replaceAll(RegExp(r'```'), '');
      try {
        final verdict = await judgeFn('''
Periksa klaim berikut dari jawaban asisten. Untuk setiap klaim, tentukan
apakah benar-benar didukung bukti. Balas dengan format persis:
VERDICT: pass  (atau VERDICT: fail)
REASON: <maks 300 char>

Klaim yang diragukan:
$flaggedText''');
        final v = (verdict ?? '').toUpperCase();
        if (v.contains('VERDICT: FAIL') || v.contains('VERDICT:FAIL')) {
          final reasonLine = verdict!
              .split('\n')
              .firstWhere((l) => l.toUpperCase().startsWith('REASON'),
                  orElse: () => '');
          add(ClaimFinding(
            claim: reasonLine.isEmpty
                ? '(evaluasi LLM gagal)'
                : reasonLine.replaceFirst(RegExp(r'^REASON:\s*', caseSensitive: false), ''),
            kind: 'llm',
            verdict: 'unverified',
            detail: 'LLM judge menilai klaim tidak terdukung',
          ));
        }
      } catch (_) {
        // fail-open: judge gagal → hasil deterministik tetap dipakai.
      }
    }

    return ClaimCriticReport(findings: findings, flagged: flagged);
  }

  Future<ClaimEvidence?> _collectEvidence() async {
    final collector = evidenceCollector;
    if (collector == null) return null;
    try {
      return await collector();
    } catch (_) {
      return null;
    }
  }

  /// P1.3 lanjutan (Fase A.4): verdict berbasis bukti exit code riil.
  /// Return null bila bukti tidak relevan/tidak tersedia — pemanggil
  /// melanjutkan ke perilaku deterministik lama.
  ClaimFinding? _evidenceVerdict(String sentence, ClaimEvidence? ev) {
    if (ev == null || !ev.hasAny) return null;
    final gitPart =
        ev.gitDiffSummary.isEmpty ? '' : ' git: ${_clip(ev.gitDiffSummary)}';

    // Klaim "semua test lulus": hanya terverifikasi bila exit code test
    // riil = 0; exit code gagal memperkuat flag dengan alasan konkret.
    if (_testsPassClaim.hasMatch(sentence)) {
      final testCode = ev.testExitCode;
      if (testCode == 0) {
        return ClaimFinding(
          claim: sentence,
          kind: 'success_assertion',
          verdict: 'verified',
          detail: 'exit code test terakhir = 0 di workspace '
              '(bukti proses lulus — bukan jaminan semantik penuh)$gitPart',
        );
      }
      if (testCode != null) {
        return ClaimFinding(
          claim: sentence,
          kind: 'success_assertion',
          verdict: 'unverified',
          detail: 'exit code test terakhir = $testCode (gagal) — klaim '
              'tidak didukung bukti$gitPart',
        );
      }
      return null;
    }

    // Klaim sukses umum (berhasil/fixed/dst.): didukung bila salah satu
    // proses verifikasi riil lulus (exit code 0).
    final lintOk = ev.lintExitCode == 0;
    final testOk = ev.testExitCode == 0;
    if (lintOk || testOk) {
      return ClaimFinding(
        claim: sentence,
        kind: 'success_assertion',
        verdict: 'verified',
        detail: 'exit code verifikasi = 0 '
            '(${lintOk && testOk ? 'lint+test' : (lintOk ? 'lint' : 'test')}) '
            'di workspace — bukan jaminan semantik penuh$gitPart',
      );
    }
    return null;
  }

  String _noEvidenceDetail(ClaimEvidence? ev) {
    if (ev == null || !ev.hasAny) {
      return 'klaim sukses tanpa bukti file/verifikasi yang bisa dicek '
          'deterministik';
    }
    final parts = <String>[
      'klaim sukses tanpa bukti file',
      if (ev.lintExitCode != null) 'lint exit ${ev.lintExitCode}',
      if (ev.testExitCode != null) 'test exit ${ev.testExitCode}',
    ];
    final gitPart =
        ev.gitDiffSummary.isEmpty ? '' : ' git: ${_clip(ev.gitDiffSummary)}';
    return '${parts.join(' — ')}$gitPart';
  }

  static String _clip(String text) =>
      text.length > 200 ? '${text.substring(0, 200)}…' : text;
}

/// Tool `critic` — review manual sebuah teks (deterministik, selalu
/// terdaftar, risk low).
class CriticTool implements Tool {
  const CriticTool();

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'critic',
        description:
            'Periksa klaim pada sebuah teks secara deterministik (file path '
            'diverifikasi ke workspace, klaim sukses tanpa bukti ditandai). '
            'Sertakan exit code lint/test riil untuk verifikasi berbasis '
            'bukti proses. Output laporan Markdown.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'text': {
              'type': 'string',
              'description': 'Teks/jawaban yang ingin diperiksa klaimnya.',
            },
            'lint_exit_code': {
              'type': 'integer',
              'description':
                  'Exit code analyzer/lint riil di workspace (opsional).',
            },
            'test_exit_code': {
              'type': 'integer',
              'description':
                  'Exit code test runner riil di workspace (opsional).',
            },
            'git_diff_summary': {
              'type': 'string',
              'description':
                  'Ringkasan `git diff --stat` read-only (opsional, bukan '
                  'bukti lulus — konteks saja).',
            },
          },
          'required': ['text'],
        },
        risk: 'low',
        timeoutSec: 30,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final text = '${args['text'] ?? ''}'.trim();
    if (text.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'argumen `text` wajib.',
        isError: true,
      );
    }
    const critic = FinalClaimCritic();
    final lintArg = args['lint_exit_code'];
    final testArg = args['test_exit_code'];
    final gitDiff = '${args['git_diff_summary'] ?? ''}'.trim();
    final hasEvidenceArgs =
        lintArg is int || testArg is int || gitDiff.isNotEmpty;
    final report = await critic.review(
      answer: text,
      workspaceRoot: ctx.workspacePath,
      evidence: hasEvidenceArgs
          ? ClaimEvidence(
              lintExitCode: lintArg is int ? lintArg : null,
              testExitCode: testArg is int ? testArg : null,
              gitDiffSummary: gitDiff,
            )
          : null,
    );
    return ToolResult(
      callId: '',
      content:
          '${report.toMarkdown()}\n\n${const JsonEncoder.withIndent('  ').convert(report.toJson())}',
    );
  }
}
