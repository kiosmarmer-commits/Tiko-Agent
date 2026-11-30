import 'dart:io';

import 'package:tiko/training_cycle.dart';
import 'package:test/test.dart';

Map<String, dynamic> _buildResult(String out) => {
      'ok': true,
      'out': out,
      'manifest': '$out.manifest.json',
      'format': 'messages',
      'counts': {'written': 10, 'read': 12},
      'sha256': 'abc',
    };

Map<String, dynamic> _suiteReport(List<String> sections) => {
      'label': 'training-cycle',
      'run_at': '2026-11-30T00:00:00.000Z',
      'scenario': 'benchmark-suite',
      'sections_run': sections,
      'summary': {
        if (sections.contains('swebench')) 'swebench_score': 80.0,
        if (sections.contains('tool_use')) 'tool_precision_rate': 0.9,
      },
    };

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('tiko-cycle-test'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('validateTrainerArgv / splitTrainerCmd', () {
    test('split whitespace tanpa shell', () {
      expect(splitTrainerCmd('  python3   train.py --epochs 3 '),
          ['python3', 'train.py', '--epochs', '3']);
    });

    test('metachar shell ditolak fail-closed', () {
      expect(validateTrainerArgv(['sh', '-c', 'ls > /tmp/x']), contains('metachar'));
      expect(validateTrainerArgv(['x', 'a;b']), contains('metachar'));
      expect(validateTrainerArgv([r'x', r'$(whoami)']), contains('metachar'));
      expect(validateTrainerArgv(['x', 'a|b']), contains('metachar'));
      expect(validateTrainerArgv(['x', 'a`b']), contains('metachar'));
      expect(validateTrainerArgv(['x', 'a<b']), contains('metachar'));
    });

    test('argv kosong / kelewat panjang ditolak', () {
      expect(validateTrainerArgv([]), contains('kosong'));
      expect(validateTrainerArgv(['ok', '']), contains('kosong'));
      expect(validateTrainerArgv(['a' * 2001]), contains('terlalu panjang'));
      expect(
        validateTrainerArgv(List.filled(65, 'a')),
        contains('terlalu banyak'),
      );
      expect(validateTrainerArgv(['llama-server', '--port', '8080']), isNull);
    });
  });

  group('parseTrainingCycleArgs', () {
    test('default', () {
      final a = parseTrainingCycleArgs([]);
      expect(a, isNotNull);
      expect(a!.outPath, isNull);
      expect(a.yes, isFalse);
      expect(a.trainerCmd, isNull);
    });

    test('opsi terbaca', () {
      final a = parseTrainingCycleArgs([
        '--out', 'd.jsonl',
        '--format', 'dpo',
        '--min-quality', '70',
        '--trainer-cmd', 'python3 train.py',
        '--yes',
        '--swebench', 'swe.jsonl',
      ]);
      expect(a!.outPath, 'd.jsonl');
      expect(a.format, 'dpo');
      expect(a.minQuality, 70);
      expect(a.trainerCmd, 'python3 train.py');
      expect(a.yes, isTrue);
      expect(a.swebenchPath, 'swe.jsonl');
    });

    test('opsi invalid → null + pesan', () {
      final msgs = <String>[];
      expect(parseTrainingCycleArgs(['--format', 'ngasal'], onUnknown: msgs.add),
          isNull);
      expect(parseTrainingCycleArgs(['--min-quality', '999'], onUnknown: msgs.add),
          isNull);
      expect(parseTrainingCycleArgs(['--x'], onUnknown: msgs.add), isNull);
      expect(msgs, isNotEmpty);
    });
  });

  group('runTrainingCycle', () {
    test('gate ditolak (consent/config) → error jujur, tidak ada file', () async {
      final r = await runTrainingCycle(
        dataDir: tmp.path,
        buildDataset: (out) async => throw ArgumentError('consent scope chat belum'),
        runSuite: () async => _suiteReport([]),
      );
      expect(r.ok, isFalse);
      expect(r.error, contains('ditolak (gate fail-closed)'));
      expect(Directory('${tmp.path}/training').existsSync(), isFalse);
    });

    test('tanpa trainer: dataset + baseline tersimpan + next steps gerbang',
        () async {
      final r = await runTrainingCycle(
        dataDir: tmp.path,
        buildDataset: (out) async {
          File(out).parent.createSync(recursive: true);
          File(out).writeAsStringSync('{}\n');
          return _buildResult(out);
        },
        runSuite: () async => _suiteReport(['swebench', 'rag_golden']),
      );
      expect(r.ok, isTrue);
      expect(r.datasetPath, isNotNull);
      expect(File(r.datasetPath!).existsSync(), isTrue);
      expect(r.baselinePath, isNotNull);
      expect(File(r.baselinePath!).existsSync(), isTrue);
      expect(r.baselineSections, ['swebench', 'rag_golden']);
      expect(r.trainerRan, isFalse);
      expect(
        r.nextSteps.any((s) => s.contains('eval suite --baseline')),
        isTrue,
      );
      expect(File('${r.cycleDir}/cycle.json').existsSync(), isTrue);
      final cycleJson = File('${r.cycleDir}/cycle.json').readAsStringSync();
      expect(cycleJson, contains('"scenario": "training-cycle"'));
    });

    test('baseline tanpa section → peringatan eksplisit di next steps',
        () async {
      final r = await runTrainingCycle(
        dataDir: tmp.path,
        buildDataset: (out) async => _buildResult(out),
        runSuite: () async => _suiteReport([]),
      );
      expect(r.ok, isTrue);
      expect(
        r.nextSteps.any((s) => s.startsWith('PERINGATAN: baseline tanpa section')),
        isTrue,
      );
    });

    test('trainer tanpa --yes: rencana dicetak, trainer tidak jalan', () async {
      var ran = false;
      final r = await runTrainingCycle(
        dataDir: tmp.path,
        buildDataset: (out) async => _buildResult(out),
        runSuite: () async => _suiteReport(['swebench']),
        trainerArgv: ['python3', 'train.py'],
        trainerConfirmed: false,
        procRunner: (argv, {workingDirectory, timeout}) async {
          ran = true;
          return const TrainingCycleProcOut(exitCode: 0, stdout: '', stderr: '');
        },
      );
      expect(r.ok, isTrue);
      expect(r.trainerRan, isFalse);
      expect(ran, isFalse);
      expect(
        r.nextSteps.any((s) => s.contains('--yes')),
        isTrue,
      );
    });

    test('trainer dengan --yes: jalan tanpa shell, exit 0 → ok', () async {
      final seen = <List<String>>[];
      final r = await runTrainingCycle(
        dataDir: tmp.path,
        buildDataset: (out) async => _buildResult(out),
        runSuite: () async => _suiteReport(['swebench']),
        trainerArgv: ['python3', 'train.py', '--epochs', '2'],
        trainerConfirmed: true,
        procRunner: (argv, {workingDirectory, timeout}) async {
          seen.add(argv);
          return const TrainingCycleProcOut(exitCode: 0, stdout: 'done', stderr: '');
        },
      );
      expect(r.ok, isTrue);
      expect(r.trainerRan, isTrue);
      expect(r.trainerExitCode, 0);
      expect(seen.single, ['python3', 'train.py', '--epochs', '2']);
    });

    test('trainer exit != 0 → fail-closed dengan error jujur', () async {
      final r = await runTrainingCycle(
        dataDir: tmp.path,
        buildDataset: (out) async => _buildResult(out),
        runSuite: () async => _suiteReport(['swebench']),
        trainerArgv: ['python3', 'train.py'],
        trainerConfirmed: true,
        procRunner: (argv, {workingDirectory, timeout}) async =>
            const TrainingCycleProcOut(exitCode: 3, stdout: '', stderr: 'OOM'),
      );
      expect(r.ok, isFalse);
      expect(r.trainerRan, isTrue);
      expect(r.trainerExitCode, 3);
      expect(r.error, contains('exit 3'));
      expect(r.error, contains('OOM'));
    });

    test('baseline invalid (scenario salah) → error jujur', () async {
      final r = await runTrainingCycle(
        dataDir: tmp.path,
        buildDataset: (out) async => _buildResult(out),
        runSuite: () async => {'scenario': 'bukan-suite'},
      );
      expect(r.ok, isFalse);
      expect(r.error, contains('scenario'));
    });

    test('buildDataset melempar error non-gate → never-raises, error jujur',
        () async {
      final r = await runTrainingCycle(
        dataDir: tmp.path,
        buildDataset: (out) async => throw StateError('disk penuh'),
        runSuite: () async => _suiteReport([]),
      );
      expect(r.ok, isFalse);
      expect(r.error, contains('training cycle gagal'));
    });

    test('--out custom dipakai (dataset di luar cycleDir)', () async {
      final customOut = '${tmp.path}/custom/ds.jsonl';
      final r = await runTrainingCycle(
        dataDir: tmp.path,
        outPath: customOut,
        buildDataset: (out) async {
          expect(out, customOut);
          File(out).parent.createSync(recursive: true);
          File(out).writeAsStringSync('{}\n');
          return _buildResult(out);
        },
        runSuite: () async => _suiteReport(['swebench']),
      );
      expect(r.ok, isTrue);
      expect(r.datasetPath, customOut);
      expect(File(customOut).existsSync(), isTrue);
    });
  });
}
