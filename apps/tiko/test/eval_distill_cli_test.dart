import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko/eval_distill_cli.dart';

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('eval_distill_cli_');
  });

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  test('dataset distilasi: turn gagal/kosong didedupe, JSONL deterministik',
      () async {
    final traj = File('${tmp.path}/traj.jsonl');
    traj.writeAsStringSync([
      jsonEncode({
        'input': 'tambahkan fitur X',
        'output': 'selesai: fitur X dibuat',
        'tools': ['write_file'],
        'success': true,
      }),
      jsonEncode({
        'input': 'tugas gagal',
        'output': '',
        'success': false,
      }),
      jsonEncode({
        'input': 'tambahkan fitur X',
        'output': 'selesai: fitur X dibuat',
        'success': true,
      }),
      jsonEncode({
        'input': '   ',
        'output': 'output tapi input kosong',
        'success': true,
      }),
      jsonEncode({
        'input': 'turn kedua sukses',
        'output': 'hasil kedua',
        'success': true,
      }),
      '{ ini baris korup',
    ].join('\n'));

    final outPath = '${tmp.path}/distilled.jsonl';
    final report = await runEvalDistill(
      trajectoryPath: traj.path,
      outPath: outPath,
    );

    expect(report.accepted, 2, reason: 'turn 1 + turn 5 (duplikat dilewati)');
    expect(report.skipped, 3,
        reason: '1 gagal + 1 duplikat + 1 input kosong');
    expect(report.corrupt, 1, reason: 'baris korup dihitung, tidak melempar');
    expect(report.wrote, isTrue);
    expect(File(outPath).existsSync(), isTrue);

    final lines = File(outPath).readAsLinesSync();
    expect(lines, hasLength(2));
    final first = jsonDecode(lines.first) as Map<String, dynamic>;
    expect(first['instruction'], 'tambahkan fitur X');
    expect(first['response'], 'selesai: fitur X dibuat');
    expect(first['harness'], 'tiko');
    expect(first['distillation'], 'harness-aware-stepwise-v1');
  });

  test('semua turn gagal → tidak ada file keluaran (wrote false)', () async {
    final traj = File('${tmp.path}/traj.jsonl');
    traj.writeAsStringSync(jsonEncode({
      'input': 'a',
      'output': 'b',
      'success': false,
    }));
    final outPath = '${tmp.path}/never.jsonl';
    final report = await runEvalDistill(
      trajectoryPath: traj.path,
      outPath: outPath,
    );
    expect(report.accepted, 0);
    expect(report.wrote, isFalse);
    expect(File(outPath).existsSync(), isFalse);
  });

  test('out dir belum ada → dibuat rekursif', () async {
    final traj = File('${tmp.path}/traj.jsonl');
    traj.writeAsStringSync(jsonEncode({
      'input': 'a',
      'output': 'b',
      'success': true,
    }));
    final outPath = '${tmp.path}/nested/deeper/distilled.jsonl';
    final report = await runEvalDistill(
      trajectoryPath: traj.path,
      outPath: outPath,
    );
    expect(report.wrote, isTrue);
    expect(File(outPath).existsSync(), isTrue);
  });

  test('clip sisi panjang mematuhi maxCharsPerSide', () async {
    final traj = File('${tmp.path}/traj.jsonl');
    traj.writeAsStringSync(jsonEncode({
      'input': 'x' * 100,
      'output': 'y' * 100,
      'success': true,
    }));
    final outPath = '${tmp.path}/distilled.jsonl';
    final report = await runEvalDistill(
      trajectoryPath: traj.path,
      outPath: outPath,
      maxCharsPerSide: 20,
    );
    expect(report.accepted, 1);
    final line = jsonDecode(
        File(outPath).readAsLinesSync().first) as Map<String, dynamic>;
    expect((line['instruction'] as String).length, 20);
    expect((line['response'] as String).length, 20);
  });

  test('--dir: semua *.jsonl terurut dibaca (format TrajectoryLogger)',
      () async {
    final dir = Directory('${tmp.path}/trajectories')..createSync();
    // sengaja ditulis tidak berurutan nama file — pembacaan wajib terurut path.
    File('${dir.path}/traj-2026-12-02.jsonl').writeAsStringSync(jsonEncode({
      'session': 's2',
      'input': 'turn dari file kedua',
      'output': 'hasil kedua',
      'tools': ['grep'],
      'latency_ms': 120,
      'success': true,
    }));
    File('${dir.path}/traj-2026-12-01.jsonl').writeAsStringSync([
      jsonEncode({
        'session': 's1',
        'input': 'turn dari file pertama',
        'output': 'hasil pertama',
        'tools': ['read_file'],
        'latency_ms': 80,
        'success': true,
      }),
      jsonEncode({
        'session': 's1',
        'input': 'turn gagal',
        'output': 'oops',
        'success': false,
      }),
      '{ korup',
    ].join('\n'));

    final outPath = '${tmp.path}/distilled.jsonl';
    final report = await runEvalDistill(
      directoryPath: dir.path,
      outPath: outPath,
    );
    expect(report.sources, 2);
    expect(report.accepted, 2);
    expect(report.corrupt, 1);
    final lines = File(outPath).readAsLinesSync();
    expect((jsonDecode(lines.first) as Map)['instruction'],
        'turn dari file pertama');
    expect((jsonDecode(lines.last) as Map)['instruction'],
        'turn dari file kedua');
  });

  test('gerbang --min-pairs gagal → tanpa file keluaran (fail-closed)',
      () async {
    final traj = File('${tmp.path}/traj.jsonl');
    traj.writeAsStringSync(jsonEncode({
      'input': 'a',
      'output': 'b',
      'success': true,
    }));
    final outPath = '${tmp.path}/gated.jsonl';
    final report = await runEvalDistill(
      trajectoryPath: traj.path,
      outPath: outPath,
      minPairs: 5,
    );
    expect(report.gatePassed, isFalse);
    expect(report.wrote, isFalse);
    expect(File(outPath).existsSync(), isFalse);
  });

  test('gerbang --min-pairs lulus → file ditulis, gatePassed true', () async {
    final traj = File('${tmp.path}/traj.jsonl');
    traj.writeAsStringSync(jsonEncode({
      'input': 'a',
      'output': 'b',
      'success': true,
    }));
    final outPath = '${tmp.path}/gated.jsonl';
    final report = await runEvalDistill(
      trajectoryPath: traj.path,
      outPath: outPath,
      minPairs: 1,
    );
    expect(report.gatePassed, isTrue);
    expect(report.wrote, isTrue);
    expect(File(outPath).existsSync(), isTrue);
  });

  test('split train/val deterministik: out = train, val-out = val', () async {
    final traj = File('${tmp.path}/traj.jsonl');
    traj.writeAsStringSync([
      for (var i = 0; i < 40; i++)
        jsonEncode({
          'input': 'instruksi nomor $i',
          'output': 'hasil nomor $i',
          'success': true,
        }),
    ].join('\n'));
    final outPath = '${tmp.path}/train.jsonl';
    final valPath = '${tmp.path}/val.jsonl';
    final report = await runEvalDistill(
      trajectoryPath: traj.path,
      outPath: outPath,
      valRatio: 0.1,
      valOutPath: valPath,
    );
    expect(report.accepted, 40);
    expect(report.trainLines, isNotNull);
    expect(report.valLines, isNotNull);
    expect(report.valLines! + report.trainLines!, 40);
    final trainLines = File(outPath).readAsLinesSync();
    final valLines = File(valPath).readAsLinesSync();
    expect(trainLines.length + valLines.length, 40);
    expect(trainLines.toSet().intersection(valLines.toSet()), isEmpty);
  });

  test('validate: dataset valid ok, dataset rusak terdeteksi', () async {
    final good = File('${tmp.path}/good.jsonl');
    good.writeAsStringSync(jsonEncode({
      'instruction': 'i',
      'response': 'r',
      'tools_used': ['t'],
      'harness': 'tiko',
      'distillation': 'harness-aware-stepwise-v1',
    }));
    final goodReport = await runEvalDistillValidate(datasetPath: good.path);
    expect(goodReport.ok, isTrue);
    expect(goodReport.validation.valid, 1);

    final bad = File('${tmp.path}/bad.jsonl');
    bad.writeAsStringSync([
      '{ korup',
      jsonEncode({
        'instruction': 'i',
        'response': 'r',
        'harness': 'tiko',
        'distillation': 'tag-salah',
      }),
    ].join('\n'));
    final badReport = await runEvalDistillValidate(datasetPath: bad.path);
    expect(badReport.ok, isFalse);
    expect(badReport.validation.invalid, 2);
    expect(badReport.toJson()['dataset'], bad.path);
  });
}
