// T1 — LiveCodeBench-style harness (`tiko eval codebench`): benchmark
// kemampuan coding dengan evaluasi berbasis EKSEKUSI nyata, bukan
// pencocokan string. Empat skenario LiveCodeBench:
//   1. `generation` — soal -> kode -> dijalankan terhadap test publik.
//   2. `self_repair` — generation + siklus perbaikan dari umpan balik test
//      yang gagal (round terbatas).
//   3. `execution` — dataset menyediakan kode + input; harness menjalankan
//      dan membandingkan output (memvalidasi mesin eksekusi + dataset,
//      deterministik, tanpa LLM).
//   4. `test_prediction` — kode + input -> LLM memprediksi output.
// Bebas kontaminasi secara konstruksi: hanya soal dengan `release_date`
// >= cutoff yang dijalankan; jumlah soal yang tersaring dilaporkan.

part of 'tiko_runtime.dart';

/// Satu kasus uji publik untuk soal codebench.
class CodebenchTest {
  const CodebenchTest({required this.input, required this.expectedOutput});

  factory CodebenchTest.fromJson(Map<String, dynamic> m) => CodebenchTest(
        input: (m['input'] ?? '').toString(),
        expectedOutput: (m['expected_output'] ?? '').toString(),
      );

  final String input;
  final String expectedOutput;
}

/// Satu soal codebench dari dataset JSONL.
class CodebenchProblem {
  const CodebenchProblem({
    required this.id,
    required this.title,
    required this.question,
    required this.releaseDate,
    this.starterCode = '',
    this.code = '',
    this.language = 'dart',
    this.tests = const [],
  });

  factory CodebenchProblem.fromJson(Map<String, dynamic> m, {int line = 0}) {
    final question = (m['question'] ?? '').toString().trim();
    if (question.isEmpty) {
      throw FormatException(
          'codebench baris ${line + 1}: "question" wajib diisi');
    }
    final rawDate = (m['release_date'] ?? '').toString().trim();
    final releaseDate = DateTime.tryParse(rawDate);
    if (releaseDate == null) {
      throw FormatException(
          'codebench baris ${line + 1}: "release_date" tidak valid '
          '(harus ISO-8601 tanggal, mis. 2025-06-01): "$rawDate"');
    }
    final tests = <CodebenchTest>[];
    final rawTests = m['tests'];
    if (rawTests is List) {
      for (final t in rawTests) {
        if (t is Map<String, dynamic>) tests.add(CodebenchTest.fromJson(t));
      }
    }
    return CodebenchProblem(
      id: (m['id'] ?? '').toString().trim().isEmpty
          ? 'codebench-${line + 1}'
          : (m['id']).toString().trim(),
      title: (m['title'] ?? '').toString().trim(),
      question: question,
      releaseDate: releaseDate,
      starterCode: (m['starter_code'] ?? '').toString(),
      code: (m['code'] ?? '').toString(),
      language: ((m['language'] ?? 'dart').toString().trim().isEmpty)
          ? 'dart'
          : (m['language']).toString().trim(),
      tests: tests,
    );
  }

  final String id;
  final String title;
  final String question;

  /// Tanggal rilis soal (gerbang kontaminasi: hanya soal >= cutoff yang
  /// dijalankan).
  final DateTime releaseDate;
  final String starterCode;

  /// Kode bawaan dataset (wajib untuk skenario `execution` dan
  /// `test_prediction`).
  final String code;
  final String language;
  final List<CodebenchTest> tests;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'question': question,
        'release_date': releaseDate.toIso8601String(),
        'language': language,
        'tests': [
          for (final t in tests)
            {'input': t.input, 'expected_output': t.expectedOutput},
        ],
      };
}

/// Parse dataset codebench JSONL. Fail-soft seperti loader SWE-bench:
/// baris korup/invalid di-skip (dihitung), tidak menggagalkan seluruhnya.
Future<CodebenchDataset> parseCodebenchFile(
  String path, {
  String? cutoffDate,
  int limit = 50,
}) async {
  final file = File(path);
  if (!file.existsSync()) {
    throw ArgumentError('dataset codebench tidak ditemukan: $path');
  }
  final cutoff = cutoffDate == null || cutoffDate.trim().isEmpty
      ? null
      : DateTime.tryParse(cutoffDate.trim());
  if (cutoffDate != null &&
      cutoffDate.trim().isNotEmpty &&
      cutoff == null) {
    throw ArgumentError('cutoff tidak valid: "$cutoffDate" (harus '
        'ISO-8601 tanggal, mis. 2025-01-01)');
  }
  final problems = <CodebenchProblem>[];
  var skippedMalformed = 0;
  var filteredByCutoff = 0;
  var lineNumber = 0;
  await for (final line in file
      .openRead()
      .transform(utf8.decoder)
      .transform(const LineSplitter())) {
    lineNumber++;
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      skippedMalformed++;
      continue;
    }
    if (decoded is! Map<String, dynamic>) {
      skippedMalformed++;
      continue;
    }
    final CodebenchProblem problem;
    try {
      problem = CodebenchProblem.fromJson(decoded, line: lineNumber - 1);
    } on FormatException {
      skippedMalformed++;
      continue;
    }
    if (cutoff != null && problem.releaseDate.isBefore(cutoff)) {
      filteredByCutoff++;
      continue;
    }
    problems.add(problem);
    if (problems.length >= limit.clamp(1, 200)) break;
  }
  return CodebenchDataset(
    problems: problems,
    skippedMalformed: skippedMalformed,
    filteredByCutoff: filteredByCutoff,
    cutoffDate: cutoffDate,
  );
}

/// Hasil parsing dataset codebench.
class CodebenchDataset {
  const CodebenchDataset({
    required this.problems,
    required this.skippedMalformed,
    required this.filteredByCutoff,
    this.cutoffDate,
  });

  final List<CodebenchProblem> problems;
  final int skippedMalformed;
  final int filteredByCutoff;
  final String? cutoffDate;
}

/// Hasil eksekusi satu program.
class CodebenchRunResult {
  const CodebenchRunResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
    required this.timedOut,
  });

  final int exitCode;
  final String stdout;
  final String stderr;
  final bool timedOut;

  bool get succeeded => !timedOut && exitCode == 0;
}

/// Jalankan kode Dart di direktori sementara via VM yang sama
/// ([Platform.executable] — tanpa ketergantungan PATH), input lewat stdin,
/// timeout keras. Direktori temp selalu dibersihkan (finally).
Future<CodebenchRunResult> runCodebenchProgram(
  String code,
  String stdinInput, {
  Duration timeout = const Duration(seconds: 20),
  Directory? workDir,
}) async {
  final dir =
      workDir ?? await Directory.systemTemp.createTemp('tiko-codebench-');
  final owned = workDir == null;
  try {
    final file = File('${dir.path}/main.dart');
    await file.writeAsString(code);
    final proc = await Process.start(Platform.executable, [file.path]);
    // Kumpulan via subscription (bukan join): kode peserta bisa menelurkan
    // proses anak latar yang menahan pipa (EOF tak pernah datang) — data
    // yang sudah masuk tetap terpakai dan harness tidak menggantung.
    final stdoutBuf = StringBuffer();
    final stderrBuf = StringBuffer();
    final stdoutDone = Completer<void>();
    final stderrDone = Completer<void>();
    void completeStdout() {
      if (!stdoutDone.isCompleted) stdoutDone.complete();
    }

    void completeStderr() {
      if (!stderrDone.isCompleted) stderrDone.complete();
    }

    final stdoutSub = proc.stdout.transform(utf8.decoder).listen(
          stdoutBuf.write,
          onDone: completeStdout,
          onError: (Object _) => completeStdout(),
        );
    final stderrSub = proc.stderr.transform(utf8.decoder).listen(
          stderrBuf.write,
          onDone: completeStderr,
          onError: (Object _) => completeStderr(),
        );
    try {
      if (stdinInput.isNotEmpty) {
        proc.stdin.write(stdinInput);
        await proc.stdin.flush();
      }
    } catch (_) {
      // best-effort: program bisa exit sebelum membaca stdin (EPIPE) —
      // eksekusi tetap dinilai dari exit code/output
    }
    unawaited(
        proc.stdin.close().catchError((Object _) {}));
    var timedOut = false;
    final timer = Timer(timeout, () {
      timedOut = true;
      proc.kill(ProcessSignal.sigkill);
    });
    final exitCode = await proc.exitCode;
    timer.cancel();
    // Batasi tunggu EOF: anak proses latar dari kode peserta bisa masih
    // memegang pipa setelah proses utama di-SIGKILL.
    await stdoutDone.future
        .timeout(const Duration(seconds: 2), onTimeout: completeStdout);
    await stderrDone.future
        .timeout(const Duration(seconds: 2), onTimeout: completeStderr);
    unawaited(stdoutSub.cancel());
    unawaited(stderrSub.cancel());
    final out = stdoutBuf.toString();
    final err = stderrBuf.toString();
    if (timedOut) {
      return const CodebenchRunResult(
        exitCode: -1,
        stdout: '',
        stderr: 'timeout eksekusi',
        timedOut: true,
      );
    }
    return CodebenchRunResult(
      exitCode: exitCode,
      stdout: out,
      stderr: err,
      timedOut: false,
    );
  } finally {
    if (owned) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {} // best-effort
    }
  }
}

/// Ekstrak blok kode dari jawaban LLM: fence ``` pertama (tag bahasa
/// diabaikan), atau seluruh teks bila tidak ada fence.
String extractCodeBlock(String text) {
  final fence = RegExp('```[a-zA-Z0-9+-]*\\s*\\n([\\s\\S]*?)```');
  final match = fence.firstMatch(text);
  if (match != null) return match.group(1)!.trim();
  return text.trim();
}

/// Normalisasi output untuk perbandingan test: trim ujung + trim tiap baris.
String normalizeCodebenchOutput(String raw) => raw
    .split('\n')
    .map((l) => l.trimRight())
    .join('\n')
    .trim();

/// Hasil menjalankan satu soal terhadap semua test publiknya.
class CodebenchTestRun {
  const CodebenchTestRun({
    required this.passed,
    required this.failures,
  });

  final bool passed;
  final List<String> failures;
}

/// Jalankan [code] terhadap seluruh test publik [problem].
Future<CodebenchTestRun> checkCodebenchSolution(
  CodebenchProblem problem,
  String code,
) async {
  final failures = <String>[];
  if (code.trim().isEmpty) {
    return const CodebenchTestRun(
        passed: false, failures: ['kode kosong']);
  }
  for (var i = 0; i < problem.tests.length; i++) {
    final t = problem.tests[i];
    final run = await runCodebenchProgram(code, t.input);
    if (run.timedOut) {
      failures.add('test ${i + 1}: timeout eksekusi');
      continue;
    }
    if (run.exitCode != 0) {
      final err = run.stderr.trim();
      failures.add(
          'test ${i + 1}: exit ${run.exitCode}${err.isEmpty ? '' : ' — ${_firstLines(err)}'}');
      continue;
    }
    if (normalizeCodebenchOutput(run.stdout) !=
        normalizeCodebenchOutput(t.expectedOutput)) {
      failures.add('test ${i + 1}: output "${_firstLines(run.stdout)}" '
          '!= diharapkan "${_firstLines(t.expectedOutput)}"');
    }
  }
  return CodebenchTestRun(passed: failures.isEmpty, failures: failures);
}

String _firstLines(String s, {int max = 200}) {
  final t = s.replaceAll('\n', ' ⏎ ').trim();
  return t.length <= max ? t : '${t.substring(0, max)}…';
}

/// Hasil chat untuk harness (didekuple dari [TikoRuntime] agar test bisa
/// menyuntik responder palsu).
class CodebenchChatResult {
  const CodebenchChatResult({
    required this.text,
    this.success = true,
    this.tokensUsed = 0,
  });

  final String text;
  final bool success;
  final int tokensUsed;
}

/// Fungsi chat yang dipakai harness (default membungkus rt.chatWithStatus).
typedef CodebenchChat = Future<CodebenchChatResult> Function(String prompt);

/// Prompt standar skenario generation/self-repair (deterministik).
String codebenchGenerationPrompt(CodebenchProblem problem,
        {String? previousCode, List<String>? failures}) =>
    'Selesaikan soal pemrograman berikut. Jawab HANYA satu blok kode Dart '
    'lengkap (dalam fence ```) yang membaca input dari stdin dan mencetak '
    'output ke stdout.\n\n'
    '${problem.title.isEmpty ? '' : 'Judul: ${problem.title}\n'}'
    'Soal:\n${problem.question}\n\n'
    '${problem.starterCode.isEmpty ? '' : 'Kerangka awal:\n${problem.starterCode}\n\n'}'
    '${previousCode == null ? '' : 'Kode sebelumnya GAGAL test berikut:\n'
        '$previousCode\n\nKegagalan:\n${failures!.join('\n')}\n\n'
        'Perbaiki kodenya. Jawab HANYA blok kode Dart yang sudah diperbaiki.\n\n'}'
    'Format: ```dart\n...kode...\n```';

/// Prompt standar skenario test_prediction.
String codebenchPredictionPrompt(CodebenchProblem problem, int testIndex) {
  final t = problem.tests[testIndex];
  return 'Perhatikan program berikut:\n\n```dart\n${problem.code}\n```\n\n'
      'Jika program dijalankan dengan input stdin berikut:\n\n'
      '${t.input.isEmpty ? '(stdin kosong)' : t.input}\n\n'
      'Apa output PERSIS yang dicetak ke stdout? Jawab HANYA output program, '
      'tanpa penjelasan, tanpa fence.';
}

/// Satu entri laporan per soal per skenario.
class CodebenchEntry {
  const CodebenchEntry({
    required this.problemId,
    required this.scenario,
    required this.passed,
    required this.reasons,
    required this.repairRounds,
    required this.tokensUsed,
    required this.durationMs,
  });

  final String problemId;
  final String scenario;
  final bool passed;
  final List<String> reasons;
  final int repairRounds;
  final int tokensUsed;
  final int durationMs;

  Map<String, dynamic> toJson() => {
        'problem_id': problemId,
        'scenario': scenario,
        'passed': passed,
        'reasons': reasons,
        'repair_rounds': repairRounds,
        'tokens_used': tokensUsed,
        'duration_ms': durationMs,
      };
}

/// Harness LiveCodeBench-style. [chat] default membungkus
/// `rt.chatWithStatus` (provider offline mock di CI). Semua soal dijalankan
/// hanya bila lolos gerbang kontaminasi (`release_date` >= cutoff).
Future<Map<String, dynamic>> runCodebenchHarness(
  TikoRuntime rt, {
  required String datasetPath,
  String? cutoffDate,
  int limit = 50,
  List<String> scenarios = const [
    'generation',
    'self_repair',
    'execution',
    'test_prediction'
  ],
  int repairRounds = 1,
  String? outPath,
  CodebenchChat? chat,
  String channel = 'eval-codebench',
}) async {
  final CodebenchChat ask = chat ??
      ((prompt) async {
        final r = await rt.chatWithStatus(
          prompt,
          sessionId: 'codebench',
          channel: channel,
          userKey: 'eval',
        );
        return CodebenchChatResult(
          text: r.text,
          success: r.success,
          tokensUsed: r.tokensUsed,
        );
      });
  final dataset = await parseCodebenchFile(
    datasetPath,
    cutoffDate: cutoffDate,
    limit: limit,
  );
  final validScenarios = scenarios
      .where((s) =>
          const ['generation', 'self_repair', 'execution', 'test_prediction']
              .contains(s))
      .toList();

  final entries = <CodebenchEntry>[];
  for (final problem in dataset.problems) {
    if (validScenarios.contains('generation')) {
      entries.add(await _codebenchGeneration(problem, ask, repairRounds: 0));
    }
    if (validScenarios.contains('self_repair')) {
      entries.add(await _codebenchGeneration(problem, ask,
          scenario: 'self_repair', repairRounds: repairRounds.clamp(0, 5)));
    }
    if (validScenarios.contains('execution')) {
      entries.add(await _codebenchExecution(problem));
    }
    if (validScenarios.contains('test_prediction')) {
      entries.add(await _codebenchPrediction(problem, ask));
    }
  }

  final byScenario = <String, Map<String, dynamic>>{};
  for (final s in validScenarios) {
    final scoped = entries.where((e) => e.scenario == s).toList();
    final passed = scoped.where((e) => e.passed).length;
    byScenario[s] = {
      'total': scoped.length,
      'passed': passed,
      'failed': scoped.length - passed,
      'pass_rate':
          scoped.isEmpty ? 0.0 : passed / scoped.length * 100.0,
    };
  }
  final passedCount = entries.where((e) => e.passed).length;
  final report = <String, dynamic>{
    'scenario': 'codebench',
    'at': DateTime.now().toUtc().toIso8601String(),
    'dataset_path': datasetPath,
    'cutoff_date': dataset.cutoffDate,
    'problems_total': dataset.problems.length,
    'skipped_malformed': dataset.skippedMalformed,
    'filtered_out_by_cutoff': dataset.filteredByCutoff,
    'repair_rounds': repairRounds.clamp(0, 5),
    'total': entries.length,
    'passed': passedCount,
    'failed': entries.length - passedCount,
    'score': entries.isEmpty ? 0.0 : passedCount / entries.length * 100.0,
    'gate_passed': entries.isNotEmpty && passedCount == entries.length,
    'scenarios': byScenario,
    'entries': [for (final e in entries) e.toJson()],
  };
  if (outPath != null && outPath.trim().isNotEmpty) {
    final out = File(outPath.trim());
    await out.create(recursive: false);
    await out.writeAsString(const JsonEncoder.withIndent('  ').convert(report));
    report['report_path'] = outPath;
  }
  return report;
}

Future<CodebenchEntry> _codebenchGeneration(
  CodebenchProblem problem,
  CodebenchChat ask, {
  String scenario = 'generation',
  int repairRounds = 0,
}) async {
  final startedAt = DateTime.now();
  var tokens = 0;
  final reasons = <String>[];
  var code = '';
  var failures = <String>[];
  var rounds = 0;
  for (var round = 0; round <= repairRounds; round++) {
    final result = await ask(
        codebenchGenerationPrompt(problem,
            previousCode: round == 0 ? null : code, failures: failures));
    tokens += result.tokensUsed;
    if (!result.success) {
      reasons.add('LLM gagal (round $round)');
      break;
    }
    code = extractCodeBlock(result.text);
    final run = await checkCodebenchSolution(problem, code);
    if (run.passed) {
      failures = const [];
      break;
    }
    failures = run.failures;
    rounds = round + 1;
    if (round == repairRounds) {
      reasons.addAll(run.failures);
    }
  }
  if (problem.tests.isEmpty) {
    reasons.add('soal tidak punya test publik — tidak dapat dinilai');
  }
  return CodebenchEntry(
    problemId: problem.id,
    scenario: scenario,
    passed: reasons.isEmpty && problem.tests.isNotEmpty,
    reasons: reasons,
    repairRounds: rounds,
    tokensUsed: tokens,
    durationMs: DateTime.now().difference(startedAt).inMilliseconds,
  );
}

Future<CodebenchEntry> _codebenchExecution(CodebenchProblem problem) async {
  final startedAt = DateTime.now();
  if (problem.code.trim().isEmpty) {
    return CodebenchEntry(
      problemId: problem.id,
      scenario: 'execution',
      passed: false,
      reasons: ['dataset tidak menyediakan "code"'],
      repairRounds: 0,
      tokensUsed: 0,
      durationMs: DateTime.now().difference(startedAt).inMilliseconds,
    );
  }
  final run = await checkCodebenchSolution(problem, problem.code);
  return CodebenchEntry(
    problemId: problem.id,
    scenario: 'execution',
    passed: run.passed && problem.tests.isNotEmpty,
    reasons: [
      ...run.failures,
      if (problem.tests.isEmpty) 'soal tidak punya test publik',
    ],
    repairRounds: 0,
    tokensUsed: 0,
    durationMs: DateTime.now().difference(startedAt).inMilliseconds,
  );
}

Future<CodebenchEntry> _codebenchPrediction(
  CodebenchProblem problem,
  CodebenchChat ask,
) async {
  final startedAt = DateTime.now();
  final reasons = <String>[];
  var tokens = 0;
  if (problem.code.trim().isEmpty || problem.tests.isEmpty) {
    return CodebenchEntry(
      problemId: problem.id,
      scenario: 'test_prediction',
      passed: false,
      reasons: ['soal butuh "code" dan minimal satu test publik'],
      repairRounds: 0,
      tokensUsed: 0,
      durationMs: DateTime.now().difference(startedAt).inMilliseconds,
    );
  }
  for (var i = 0; i < problem.tests.length; i++) {
    final result = await ask(codebenchPredictionPrompt(problem, i));
    tokens += result.tokensUsed;
    if (!result.success) {
      reasons.add('LLM gagal (test ${i + 1})');
      continue;
    }
    if (normalizeCodebenchOutput(result.text) !=
        normalizeCodebenchOutput(problem.tests[i].expectedOutput)) {
      reasons.add('test ${i + 1}: prediksi "${_firstLines(result.text)}" '
          '!= "${_firstLines(problem.tests[i].expectedOutput)}"');
    }
  }
  return CodebenchEntry(
    problemId: problem.id,
    scenario: 'test_prediction',
    passed: reasons.isEmpty,
    reasons: reasons,
    repairRounds: 0,
    tokensUsed: tokens,
    durationMs: DateTime.now().difference(startedAt).inMilliseconds,
  );
}
