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
}
