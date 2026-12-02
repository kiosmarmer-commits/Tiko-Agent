import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;

import 'path_safety.dart';
import 'sandbox.dart';

/// Fase B — `verify_project`: jalankan perintah verifikasi (build/test/
/// analyze) sebagai gate objektif loop coding/debugging. Bukan tebakan
/// model: hasilnya exit code nyata + output (tail) yang menjadi umpan balik.
///
/// Keamanan setara `shell`:
/// - metacharacter shell dilarang (tanpa pipe/redirect/`&&`) — perintah
///   verifikasi memang satu perintah langsung;
/// - argumen path-like divalidasi PathSafety (symlink-aware, fail-closed);
/// - jalur eksekusi via [SandboxRunner] yang sama (jail workspace).
class VerifyOutcome {
  const VerifyOutcome({
    required this.ok,
    required this.exitCode,
    required this.output,
    this.command,
    this.processError,
  });

  final bool ok;
  final int exitCode;
  final String output;
  final String? command;

  /// Terisi bila proses tidak bisa dijalankan sama sekali (toolchain
  /// tidak ada di PATH) — dipakai mode `auto` untuk lompat ke kandidat
  /// berikutnya, alih-alih menganggap party verifikasi gagal.
  final ProcessException? processError;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        'exit_code': exitCode,
        if (command != null) 'command': command,
        'output': output,
      };
}

/// S19-C — deteksi toolchain verifikasi dari manifest project di [root].
/// Data-driven (menambah bahasa = menambah entri), urutan = prioritas.
/// Perintah dipilih yang pasti read-only/analyze (bukan build penuh) dan
/// tanpa metachar (kontrak [runVerification]).
List<String> detectVerifyCandidates(String root) {
  final out = <String>[];
  final pubspec = File(p.join(root, 'pubspec.yaml'));
  if (pubspec.existsSync()) {
    final content = pubspec.readAsStringSync();
    final usesFlutter =
        content.contains('sdk: flutter') || content.contains('sdk: flutter ');
    out.add(usesFlutter ? 'flutter analyze' : 'dart analyze');
  }
  if (File(p.join(root, 'go.mod')).existsSync()) out.add('go vet ./...');
  if (File(p.join(root, 'Cargo.toml')).existsSync()) out.add('cargo check');
  if (File(p.join(root, 'tsconfig.json')).existsSync()) {
    out.add('npx tsc --noEmit');
  }
  return out;
}

/// Ringkasan hasil test yang diparse dari output runner (heuristik
/// multi-runner, null-tolerant: field yang tidak bisa ditentukan tetap
/// null, parsing tidak pernah throw). Didukung: dart/flutter test,
/// pytest, go test, cargo test, jest/vitest/mocha (npm).
Map<String, dynamic> parseTestSummary(String output) {
  int? passed;
  int? failed;
  int? skipped;
  final failures = <Map<String, String>>[];

  // dart/flutter test — token progres terakhir '+N -M' dan marker.
  final dartProgress =
      RegExp(r'\+(\d+)(?:\s+-(\d+))?(?::|$)').allMatches(output).toList();
  final allPassed = output.contains('All tests passed!');
  final someFailed = output.contains('Some tests failed');
  if (allPassed || someFailed || dartProgress.isNotEmpty) {
    if (dartProgress.isNotEmpty) {
      final last = dartProgress.last;
      passed = int.tryParse(last.group(1)!);
      failed = int.tryParse(last.group(2) ?? '') ?? (someFailed ? null : 0);
    }
    for (final m in RegExp(r':\s*(.+?)\s*\[E\]\s*$', multiLine: true)
        .allMatches(output)) {
      failures.add({'name': m.group(1)!.trim(), 'message': ''});
    }
    if (failed == null && failures.isNotEmpty) failed = failures.length;
  }

  // pytest — baris ringkasan 'N passed, M failed, K skipped' (dengan atau
  // tanpa pembungkus '=== ... ===').
  final pytest = RegExp(r'\b(\d+) passed\b').firstMatch(output) ??
      RegExp(r'\b(\d+) failed\b').firstMatch(output);
  if (pytest != null) {
    int? grab(String unit) {
      final m = RegExp('(\\d+) $unit').firstMatch(output);
      return m == null ? null : int.tryParse(m.group(1)!);
    }

    passed ??= grab('passed');
    failed ??= grab('failed');
    skipped ??= grab('skipped');
    for (final m in RegExp(r'^(?:FAILED|ERROR)\s+(\S+)', multiLine: true)
        .allMatches(output)) {
      failures.add({'name': m.group(1)!, 'message': ''});
    }
  }

  // go test — '--- FAIL: TestX' + 'ok'/'FAIL' per paket.
  final goFails =
      RegExp(r'^--- FAIL:\s*(\S+)', multiLine: true).allMatches(output);
  if (goFails.isNotEmpty) {
    for (final m in goFails) {
      failures.add({'name': m.group(1)!, 'message': ''});
    }
    failed ??= goFails.length;
  }
  final goOk = RegExp(r'^ok\s+\S+\s+[\d.]+s', multiLine: true).allMatches(output);
  if (goOk.isNotEmpty && passed == null && failed == null) {
    passed = goOk.length;
  }

  // cargo test — 'test result: ok. N passed; M failed; K ignored'.
  final cargo = RegExp(
    r'test result:\s*\w+\.\s*(\d+) passed;\s*(\d+) failed;\s*(\d+) ignored',
  ).firstMatch(output);
  if (cargo != null) {
    passed = int.tryParse(cargo.group(1)!);
    failed = int.tryParse(cargo.group(2)!);
    skipped = int.tryParse(cargo.group(3)!);
  }

  // jest/vitest — 'Tests: N passed, M failed' / mocha 'N passing, M failing'.
  final jest = RegExp(r'Tests:\s*(\d+) passed(?:,\s*(\d+) failed)?')
      .firstMatch(output);
  final mochaPassing =
      RegExp(r'^\s*(\d+) passing', multiLine: true).firstMatch(output);
  final mochaFailing =
      RegExp(r'^\s*(\d+) failing', multiLine: true).firstMatch(output);
  if (jest != null) {
    passed = int.tryParse(jest.group(1)!);
    failed = jest.group(2) == null ? 0 : int.tryParse(jest.group(2)!);
  } else if (mochaPassing != null || mochaFailing != null) {
    passed = mochaPassing == null ? null : int.tryParse(mochaPassing.group(1)!);
    failed = mochaFailing == null ? null : int.tryParse(mochaFailing.group(1)!);
  }

  // Analisis statis dart analyzer — 'N issues found' + 'No issues found!'.
  final noIssues = output.contains('No issues found!');
  final issuesFound =
      RegExp(r'(\d+) issues? found').firstMatch(output);

  final hasAny = passed != null ||
      failed != null ||
      skipped != null ||
      failures.isNotEmpty ||
      noIssues ||
      issuesFound != null;
  if (!hasAny) return const {};
  return {
    if (passed != null) 'passed': passed,
    if (failed != null) 'failed': failed,
    if (skipped != null) 'skipped': skipped,
    'failures': failures.take(20).toList(),
    if (noIssues) 'analysis_clean': true,
    if (issuesFound != null) 'analysis_issues': int.tryParse(issuesFound.group(1)!),
  };
}

/// Metacharacter yang dilarang — kontrak sama dengan `ShellTool`.
const kVerifyForbiddenMetachars = [
  ';', '&&', '||', '|', '`', r'$(', '>', '<', '\n', '\r', '\t',
];

/// Jalankan satu perintah verifikasi di dalam workspace. Tidak pernah
/// throw: command invalid / spawn gagal menghasilkan [VerifyOutcome] dengan
/// `ok: false` dan penanda jujur.
///
/// [unsandboxedFallback]: bila tidak ada OS sandbox (SandboxKind.none
/// fail-closed), jalankan via `Process.run(argv, workingDirectory: root)` —
/// argv array TANPA shell (tidak ada interpretasi metachar), cwd dijail ke
/// workspace, dan PathSafety tetap memvalidasi argumen path-like. Ini
/// lebih ketat dari `sh -c` dan diperlukan agar gate verifikasi tetap
/// jalan di host tanpa docker/bwrap (mis. laptop user / CI).
Future<VerifyOutcome> runVerification(
  String cmd, {
  required String workspacePath,
  SandboxRunner? sandbox,
  bool unsandboxedFallback = true,
  Duration timeout = const Duration(seconds: 180),
  int maxOutputChars = 8000,
}) async {
  final trimmed = cmd.trim();
  for (final m in kVerifyForbiddenMetachars) {
    if (trimmed.contains(m)) {
      return VerifyOutcome(
        ok: false,
        exitCode: -1,
        output: 'error: Metacharacter shell dilarang: $m',
        command: cmd,
      );
    }
  }
  final parts =
      trimmed.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) {
    return const VerifyOutcome(
      ok: false,
      exitCode: -1,
      output: 'error: perintah verifikasi kosong',
    );
  }
  final root = p.normalize(Directory(workspacePath).absolute.path);
  for (final part in parts.skip(1)) {
    final value = part.startsWith('-') && part.contains('=')
        ? part.substring(part.indexOf('=') + 1)
        : part.startsWith('-')
            ? null
            : part;
    if (value == null || value.isEmpty) continue;
    final resolved = PathSafety.resolveInRoot(root, value);
    if (resolved == null) {
      return VerifyOutcome(
        ok: false,
        exitCode: -1,
        output: 'error: path argumen di luar workspace: $part',
        command: cmd,
      );
    }
  }
  final effectiveSandbox = sandbox ??
      SandboxRunner(kind: SandboxKind.none, workspacePath: root);
  final unsandboxed = unsandboxedFallback && effectiveSandbox.kind == SandboxKind.none;
  try {
    final ProcessResult result = unsandboxed
        ? await (Process.run(parts.first, parts.sublist(1),
                    workingDirectory: root)
                .timeout(timeout))
        : await effectiveSandbox.run(parts, timeout: timeout);
    final buf = StringBuffer();
    final stdoutText = result.stdout as String? ?? '';
    final stderrText = result.stderr as String? ?? '';
    if (stdoutText.isNotEmpty) buf.writeln(stdoutText);
    if (stderrText.isNotEmpty) buf.writeln('--- stderr ---\n$stderrText');
    var output = buf.toString().trim();
    if (output.length > maxOutputChars) {
      output =
          '${output.substring(output.length - maxOutputChars)}\n…[dipotong depan]';
    }
    return VerifyOutcome(
      ok: result.exitCode == 0,
      exitCode: result.exitCode,
      output: output.isEmpty ? '(tanpa output)' : output,
      command: cmd,
    );
  } catch (e) {
    final processError = e is ProcessException ? e : null;
    return VerifyOutcome(
      ok: false,
      exitCode: -1,
      output: processError != null
          ? 'error: toolchain tidak tersedia (${processError.executable})'
          : 'error: perintah verifikasi gagal jalan ($e)',
      command: cmd,
      processError: processError,
    );
  }
}

class VerifyProjectTool implements Tool {
  VerifyProjectTool({required this.workspaceRoot, this.sandbox,
      this.unsandboxedFallback = true});

  final String workspaceRoot;
  final SandboxRunner? sandbox;

  /// Bila tidak ada OS sandbox: boleh argv-exec tanpa shell (lihat
  /// [runVerification]). Default true agar gate verifikasi tersedia
  /// di host tanpa docker/bwrap; set false untuk mengetat.
  final bool unsandboxedFallback;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'verify_project',
        description:
            'Jalankan perintah verifikasi (build/test/analyze) di workspace '
            'dan laporkan exit code + output. Dipakai untuk membuktikan '
            'perbaikan; bukan asumsi.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'cmd': {
              'type': 'string',
              'description':
                  'Perintah verifikasi, mis. "dart analyze" atau "dart test". '
                  'Tanpa pipe/redirect/&&. Kosongkan bila auto=true.',
            },
            'auto': {
              'type': 'boolean',
              'description':
                  'S19-C: deteksi toolchain dari manifest project (pubspec/'
                  'go.mod/Cargo.toml/tsconfig) lalu jalankan kandidat verifikasi '
                  'nyata yang pertama tersedia. Diabaikan bila cmd diisi.',
            },
            'timeout_sec': {
              'type': 'integer',
              'description': 'Batas waktu 15..600 detik (default 180).',
            },
          },
        },
        risk: 'high',
        timeoutSec: 600,
        maxOutputChars: 12000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final cmd = (args['cmd'] as String?)?.trim() ?? '';
    final timeoutSec = (args['timeout_sec'] as num?)?.toInt();
    final timeout = Duration(seconds: (timeoutSec ?? 180).clamp(15, 600));
    if (cmd.isEmpty) {
      final auto = args['auto'] == true;
      if (!auto) {
        return const ToolResult(
          callId: '',
          content: 'error: cmd kosong (isi cmd atau auto=true)',
          isError: true,
        );
      }
      final root = p.normalize(Directory(ctx.workspacePath).absolute.path);
      final candidates = detectVerifyCandidates(root);
      if (candidates.isEmpty) {
        return const ToolResult(
          callId: '',
          content:
              'tidak ada manifest verifikasi dikenali di root workspace '
              '(didukung: pubspec.yaml, go.mod, Cargo.toml, tsconfig.json)',
          isError: true,
        );
      }
      for (final candidate in candidates) {
        final outcome = await runVerification(
          candidate,
          workspacePath: ctx.workspacePath,
          sandbox: sandbox,
          unsandboxedFallback: unsandboxedFallback,
          timeout: timeout,
          maxOutputChars: 8000,
        );
        if (outcome.processError != null) continue;
        return ToolResult(
          callId: '',
          content: _contentWithSummary(
            prefix: '[auto] kandidat: $candidate',
            outcome: outcome,
          ),
          isError: !outcome.ok,
        );
      }
      return ToolResult(
        callId: '',
        content:
            'tidak ada toolchain verifikasi tersedia di PATH (kandidat: '
            '${candidates.join(', ')}) — jalankan `tiko doctor --fix` atau '
            'pasang manual, lalu ulangi',
        isError: true,
      );
    }
    final outcome = await runVerification(
      cmd,
      workspacePath: ctx.workspacePath,
      sandbox: sandbox,
      unsandboxedFallback: unsandboxedFallback,
      timeout: timeout,
      maxOutputChars: 8000,
    );
    return ToolResult(
      callId: '',
      content: _contentWithSummary(prefix: null, outcome: outcome),
      isError: !outcome.ok,
    );
  }

  /// Output + blok ringkasan test terstruktur (parseTestSummary) bila
  /// output dikenali sebagai hasil test/analyze.
  static String _contentWithSummary({
    required String? prefix,
    required VerifyOutcome outcome,
  }) {
    final parts = <String>[
      if (prefix != null) prefix,
      outcome.ok ? 'VERIFIKASI OK' : 'VERIFIKASI GAGAL',
      'exit: ${outcome.exitCode}',
    ];
    final summary = parseTestSummary(outcome.output);
    if (summary.isNotEmpty) {
      parts
        ..add('--- ringkasan ---')
        ..add(jsonEncode(summary));
    }
    parts
      ..add('--- output ---')
      ..add(outcome.output);
    return parts.join('\n');
  }
}
