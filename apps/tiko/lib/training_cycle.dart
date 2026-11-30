/// V2 otonomi — `tiko training cycle`: orkestrasi satu-perintah pipeline
/// training AI lokal (docs/21 §3) yang sebelumnya harus diketik manual.
///
/// Urutan (semua gerbang fail-closed dari komponen yang sudah ada, tanpa
/// algoritma baru):
///
/// 1. **Build dataset** — `TrainingDatasetBuilder` (consent `chat` +
///    `training_data.enabled` wajib; redaksi + dedupe + manifest sha256).
/// 2. **Baseline eval suite** — `BenchmarkSuite` dijalankan SEBELUM training;
///    laporan disimpan `<cycleDir>/eval-baseline.json` dan menjadi baseline
///    gerbang regresi pasca-training (docs/21 §4). Baseline tanpa section
///    (tanpa `--swebench`/`--apibank`/`--rag`) tetap sah tapi dilaporkan —
///    gerbang nanti akan gagal karena section hilang (fail-closed).
/// 3. **Trainer eksternal (opsional)** — `--trainer-cmd` dipecah argv TANPA
///    shell; metachar ditolak (semangat ShellPolicy/verify_project). Wajib
///    `--yes` (human-in-loop, pola `doctor --fix`); tanpa `--yes` modul
///    mengembalikan rencana + langkah berikutnya tanpa menjalankan apa pun.
///    Tiko TIDAK menjadi trainer (docs/20 §6) — perintah ini hanya menjalankan
///    perintah milik user (MLX/llama.cpp/Unsloth) dan melaporkan exit-nya.
/// 4. **Laporan siklus** — `<cycleDir>/cycle.json` (tulis atomik tmp+rename)
///    + `next_steps` jujur: pasang adapter sebagai provider, restart daemon,
///    lalu `tiko eval suite --baseline <eval-baseline.json>` (exit 1 saat
///    regresi), dan `tiko training unlearn` bila user menarik izin.
///
/// Kontrak: [runTrainingCycle] never-raises terhadap caller; kegagalan jujur
/// di [TrainingCycleResult.error]. Pasca-training Tiko tidak meng-swap model
/// otomatis — pergantian provider adalah keputusan user dengan gerbang eval.
library;

import 'dart:convert';
import 'dart:io';

/// Runner proses trainer eksternal (di-inject agar mudah diuji).
typedef TrainingCycleProcRunner = Future<TrainingCycleProcOut> Function(
  List<String> argv, {
  String? workingDirectory,
  Duration? timeout,
});

/// Hasil proses trainer (bentuk minimal `ProcessResult`).
class TrainingCycleProcOut {
  const TrainingCycleProcOut({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
  });

  final int exitCode;
  final String stdout;
  final String stderr;
}

/// Timeout default trainer eksternal (training LoRA lokal bisa lama).
const kTrainingCycleTrainerTimeout = Duration(minutes: 120);

/// Opsi `tiko training cycle`.
class TrainingCycleArgs {
  const TrainingCycleArgs({
    this.outPath,
    this.format,
    this.minQuality,
    this.includeFailures = false,
    this.label,
    this.swebenchPath,
    this.apibankPath,
    this.ragPath,
    this.trainerCmd,
    this.yes = false,
  });

  /// Path dataset; null → otomatis `<cycleDir>/dataset.jsonl`.
  final String? outPath;

  /// `messages|sharegpt|dpo|text`; null → ikuti config `training_data.format`.
  final String? format;
  final int? minQuality;
  final bool includeFailures;
  final String? label;
  final String? swebenchPath;
  final String? apibankPath;
  final String? ragPath;

  /// Perintah trainer eksternal MENTAH (string); dipecah argv tanpa shell.
  final String? trainerCmd;
  final bool yes;
}

/// Parse argumen `tiko training cycle`; null bila ada opsi tak dikenal.
TrainingCycleArgs? parseTrainingCycleArgs(
  List<String> args, {
  void Function(String message)? onUnknown,
}) {
  const valueOpts = [
    '--out',
    '--format',
    '--min-quality',
    '--label',
    '--swebench',
    '--apibank',
    '--rag',
    '--trainer-cmd',
  ];
  const flags = ['--include-failures', '--yes'];
  String? opt(String key, List<String> args) {
    for (var i = 0; i < args.length; i++) {
      if (args[i] == key && i + 1 < args.length) return args[i + 1];
    }
    return null;
  }

  bool flag(String key) => args.contains(key);

  // Fail-closed: opsi yang tidak dikenal ditolak, bukan diabaikan diam-diam.
  // Nilai yang mengikuti opsi bernilai dilewati (bukan token opsi).
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (valueOpts.contains(a)) {
      if (i + 1 >= args.length) {
        onUnknown?.call('opsi $a butuh nilai');
        return null;
      }
      i++;
      continue;
    }
    if (!flags.contains(a)) {
      onUnknown?.call('opsi tidak dikenal: $a');
      return null;
    }
  }

  var minQuality = -1;
  final minQRaw = opt('--min-quality', args);
  if (minQRaw != null) {
    final parsed = int.tryParse(minQRaw);
    if (parsed == null || parsed < 0 || parsed > 100) {
      onUnknown?.call('--min-quality harus bilangan 0..100');
      return null;
    }
    minQuality = parsed;
  }
  final fmt = opt('--format', args);
  if (fmt != null &&
      fmt != 'messages' &&
      fmt != 'sharegpt' &&
      fmt != 'dpo' &&
      fmt != 'text') {
    onUnknown?.call('--format tidak valid: "$fmt" (messages | sharegpt | dpo | text)');
    return null;
  }
  return TrainingCycleArgs(
    outPath: opt('--out', args),
    format: fmt,
    minQuality: minQuality < 0 ? null : minQuality,
    includeFailures: flag('--include-failures'),
    label: opt('--label', args),
    swebenchPath: opt('--swebench', args),
    apibankPath: opt('--apibank', args),
    ragPath: opt('--rag', args),
    trainerCmd: opt('--trainer-cmd', args),
    yes: flag('--yes'),
  );
}

/// Laporan akhir siklus — jujur dan serializable.
class TrainingCycleResult {
  const TrainingCycleResult({
    required this.ok,
    this.error,
    this.cycleDir,
    this.datasetPath,
    this.baselinePath,
    this.baselineSections = const [],
    this.trainerArgv = const [],
    this.trainerRan = false,
    this.trainerExitCode,
    this.nextSteps = const [],
    this.log = const [],
  });

  final bool ok;
  final String? error;
  final String? cycleDir;
  final String? datasetPath;
  final String? baselinePath;
  final List<String> baselineSections;
  final List<String> trainerArgv;
  final bool trainerRan;
  final int? trainerExitCode;
  final List<String> nextSteps;
  final List<String> log;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        'scenario': 'training-cycle',
        if (cycleDir != null) 'cycle_dir': cycleDir,
        if (datasetPath != null) 'dataset': datasetPath,
        if (baselinePath != null) 'eval_baseline': baselinePath,
        'baseline_sections': baselineSections,
        'trainer': {
          'argv': trainerArgv,
          'ran': trainerRan,
          if (trainerExitCode != null) 'exit_code': trainerExitCode,
        },
        'next_steps': nextSteps,
        if (error != null) 'error': error,
      };
}

/// Validasi argv trainer: tanpa shell → tolak metachar, argv kosong, arg
/// terlalu panjang, dan jumlah arg tidak masuk akal. Fail-closed.
String? validateTrainerArgv(List<String> argv) {
  if (argv.isEmpty) return 'perintah trainer kosong';
  if (argv.length > 64) return 'terlalu banyak argumen (>64)';
  final meta = RegExp(r'[;&|`$(){}><]');
  for (final a in argv) {
    if (a.isEmpty) return 'argumen kosong di dalam --trainer-cmd';
    if (a.length > 2000) return 'argumen terlalu panjang (>2000 char)';
    if (meta.hasMatch(a)) {
      return 'argumen mengandung metachar shell (ditolak fail-closed): "$a"';
    }
  }
  return null;
}

/// Pecah `--trainer-cmd` menjadi argv (split whitespace, tanpa shell).
List<String> splitTrainerCmd(String cmd) =>
    cmd.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();

/// Jalankan siklus training end-to-end. Never-raises.
///
/// [buildDataset] wajib menulis dataset ke [outPath yang diberikan] dan
/// mengembalikan JSON hasil build (gate consent/config dilempar sebagai
/// `ArgumentError` oleh builder — dilaporkan jujur). [runSuite] mengembalikan
/// JSON laporan `BenchmarkSuite` (harus `scenario == 'benchmark-suite'`).
Future<TrainingCycleResult> runTrainingCycle({
  required String dataDir,
  required Future<Map<String, dynamic>> Function(String outPath) buildDataset,
  required Future<Map<String, dynamic>> Function() runSuite,
  List<String>? trainerArgv,
  bool trainerConfirmed = false,
  String? outPath,
  TrainingCycleProcRunner? procRunner,
  void Function(String line)? onLog,
}) async {
  final log = <String>[];
  void say(String line) {
    log.add(line);
    onLog?.call(line);
  }

  final cycleId = 'cycle-${DateTime.now().millisecondsSinceEpoch}';
  final cycleDir = '$dataDir/training/$cycleId';

  try {
    // --- 1. Build dataset ---------------------------------------------------
    final resolvedOut =
        (outPath != null && outPath.trim().isNotEmpty) ? outPath : '$cycleDir/dataset.jsonl';
    say('1/3 build dataset → $resolvedOut');
    Map<String, dynamic> buildResult;
    try {
      buildResult = await buildDataset(resolvedOut);
    } on ArgumentError catch (e) {
      return TrainingCycleResult(
        ok: false,
        cycleDir: cycleDir,
        log: log,
        error: 'build dataset ditolak (gate fail-closed): ${e.message}',
      );
    }
    final datasetPath =
        (buildResult['out'] as String?) ?? (buildResult['path'] as String?) ?? resolvedOut;
    final counts = buildResult['counts'];
    say('dataset siap: ${counts is Map ? counts['written'] ?? '?' : '?'} baris '
        '(manifest sha256 tercatat)');

    // --- 2. Baseline eval suite ---------------------------------------------
    say('2/3 eval suite baseline (sebelum training)...');
    final pre = await runSuite();
    if (pre['scenario'] != 'benchmark-suite') {
      return TrainingCycleResult(
        ok: false,
        cycleDir: cycleDir,
        datasetPath: datasetPath,
        log: log,
        error: 'laporan eval suite tidak valid (scenario != benchmark-suite)',
      );
    }
    final baselinePath = '$cycleDir/eval-baseline.json';
    if (!_writeAtomic(baselinePath, pre)) {
      return TrainingCycleResult(
        ok: false,
        cycleDir: cycleDir,
        datasetPath: datasetPath,
        log: log,
        error: 'gagal menulis baseline: $baselinePath',
      );
    }
    final sections = (pre['sections_run'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();
    say('baseline disimpan: $baselinePath (section: '
        '${sections.isEmpty ? 'TIDAK ADA' : sections.join(', ')})');
    final nextSteps = <String>[
      'baseline pre-training: $baselinePath',
      if (sections.isEmpty)
        'PERINGATAN: baseline tanpa section — tambahkan --swebench/--apibank/--rag '
            'agar gerbang regresi bermakna (section hilang = gate gagal)',
    ];

    // --- 3. Trainer eksternal (opsional) ------------------------------------
    var trainerRan = false;
    int? trainerExit;
    final argv = trainerArgv ?? const <String>[];
    if (argv.isNotEmpty) {
      final invalid = validateTrainerArgv(argv);
      if (invalid != null) {
        return TrainingCycleResult(
          ok: false,
          cycleDir: cycleDir,
          datasetPath: datasetPath,
          baselinePath: baselinePath,
          baselineSections: sections,
          trainerArgv: argv,
          log: log,
          error: 'trainer ditolak: $invalid',
        );
      }
      if (!trainerConfirmed) {
        say('trainer TIDAK dijalankan (butuh --yes, human-in-loop).');
        say('rencana: ${argv.join(' ')}');
        return TrainingCycleResult(
          ok: true,
          cycleDir: cycleDir,
          datasetPath: datasetPath,
          baselinePath: baselinePath,
          baselineSections: sections,
          trainerArgv: argv,
          trainerRan: false,
          nextSteps: [
            'review perintah trainer di atas, ulangi dengan --yes untuk menjalankannya',
            ...postTrainingSteps(datasetPath, baselinePath),
          ],
          log: log,
        );
      }
      say('3/3 menjalankan trainer eksternal (tanpa shell): ${argv.join(' ')}');
      final runner = procRunner ?? _defaultProcRunner;
      TrainingCycleProcOut out;
      try {
        out = await runner(
          argv,
          workingDirectory: Directory.systemTemp.path,
          timeout: kTrainingCycleTrainerTimeout,
        );
      } catch (e) {
        return TrainingCycleResult(
          ok: false,
          cycleDir: cycleDir,
          datasetPath: datasetPath,
          baselinePath: baselinePath,
          baselineSections: sections,
          trainerArgv: argv,
          log: log,
          error: 'trainer gagal dijalankan: $e',
        );
      }
      trainerRan = true;
      trainerExit = out.exitCode;
      if (out.exitCode != 0) {
        return TrainingCycleResult(
          ok: false,
          cycleDir: cycleDir,
          datasetPath: datasetPath,
          baselinePath: baselinePath,
          baselineSections: sections,
          trainerArgv: argv,
          trainerRan: true,
          trainerExitCode: out.exitCode,
          log: log,
          error: 'trainer exit ${out.exitCode}: ${_tail(out.stderr, out.stdout)}',
        );
      }
      say('trainer selesai (exit 0).');
    } else {
      say('3/3 trainer dilewati (tanpa --trainer-cmd).');
    }

    // --- 4. Laporan siklus ----------------------------------------------------
    if (!trainerRan) {
      nextSteps.add('jalankan trainer eksternal atas dataset: $datasetPath');
    }
    nextSteps.addAll(postTrainingSteps(datasetPath, baselinePath));
    final report = TrainingCycleResult(
      ok: true,
      cycleDir: cycleDir,
      datasetPath: datasetPath,
      baselinePath: baselinePath,
      baselineSections: sections,
      trainerArgv: argv,
      trainerRan: trainerRan,
      trainerExitCode: trainerExit,
      nextSteps: nextSteps,
      log: log,
    );
    _writeAtomic('$cycleDir/cycle.json', report.toJson());
    say('laporan siklus: $cycleDir/cycle.json');
    return report;
  } catch (e) {
    return TrainingCycleResult(
      ok: false,
      cycleDir: cycleDir,
      log: log,
      error: 'training cycle gagal: $e',
    );
  }
}

/// Langkah pasca-training (docs/21 §3-4): pasang adapter → restart → gerbang.
List<String> postTrainingSteps(String datasetPath, String baselinePath) => [
      'pasang adapter hasil training sebagai provider lokal (tipe `llamacpp`) di config',
      'restart daemon: tiko daemon restart',
      'gerbang regresi: tiko eval suite --baseline $baselinePath (exit 1 bila skor turun)',
      'bila menarik izin: tiko training unlearn --scope chat --dataset $datasetPath',
    ];

Future<TrainingCycleProcOut> _defaultProcRunner(
  List<String> argv, {
  String? workingDirectory,
  Duration? timeout,
}) async {
  final r = await Process.run(
    argv.first,
    argv.sublist(1),
    workingDirectory: workingDirectory,
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  ).timeout(timeout ?? kTrainingCycleTrainerTimeout);
  return TrainingCycleProcOut(
    exitCode: r.exitCode,
    stdout: r.stdout.toString(),
    stderr: r.stderr.toString(),
  );
}

bool _writeAtomic(String path, Map<String, dynamic> json) {
  try {
    final f = File(path);
    f.parent.createSync(recursive: true);
    final tmp = File('${f.path}.tmp');
    tmp.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(json)}\n',
      flush: true,
    );
    tmp.renameSync(f.path);
    return true;
  } catch (_) {
    return false;
  }
}

String _tail(String? stderr, String? stdout) {
  final s = ((stderr ?? '').trim().isNotEmpty ? stderr : stdout) ?? '';
  final t = s.trim();
  if (t.isEmpty) return 'tidak ada output';
  return t.length <= 400 ? t : '…${t.substring(t.length - 400)}';
}
