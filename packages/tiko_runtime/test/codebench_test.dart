import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

/// T1 — LiveCodeBench-style harness: evaluasi coding berbasis eksekusi
/// nyata (bukan pencocokan string) dengan 4 skenario + gerbang kontaminasi
/// release_date >= cutoff.
void main() {
  TikoRuntime? rt;
  Directory? temp;

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('t1-codebench-');
    final config = File(p.join(temp!.path, 'agent.yaml'));
    await config.writeAsString('''
profile: default
workspace: ${temp!.path}/workspace
data_dir: ${temp!.path}/data
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
''');
    rt = await TikoRuntime.create(configPath: config.path, safe: false);
  });

  tearDownAll(() async {
    await rt?.close();
    final dir = temp;
    if (dir != null && dir.existsSync()) {
      await dir.delete(recursive: true);
    }
  });

  String writeDataset(String name, List<Map<String, dynamic>> rows) {
    final file = File(p.join(temp!.path, name));
    file.writeAsStringSync(
        '${rows.map(jsonEncode).join('\n')}\n');
    return file.path;
  }

  CodebenchChat cannedChat(List<String> responses) {
    var i = 0;
    return (prompt) async {
      if (i >= responses.length) {
        return const CodebenchChatResult(text: '', success: false);
      }
      return CodebenchChatResult(text: responses[i++], tokensUsed: 10);
    };
  }

  group('parseCodebenchFile', () {
    test('parse baris valid + gerbang kontaminasi cutoff + skip korup',
        () async {
      final path = writeDataset('mixed.jsonl', [
        {
          'id': 'sum-2025',
          'title': 'Sum',
          'question': 'Baca dua bilangan, cetak jumlahnya.',
          'release_date': '2025-06-01',
          'language': 'dart',
          'tests': [
            {'input': '1 2', 'expected_output': '3'},
          ],
        },
        {
          'id': 'old-2024',
          'title': 'Old',
          'question': 'Soal lama (terkontaminasi).',
          'release_date': '2024-01-01',
          'tests': [
            {'input': '', 'expected_output': 'x'},
          ],
        },
        {'question': ''},
      ]);
      final dataset = await parseCodebenchFile(path, cutoffDate: '2025-01-01');
      expect(dataset.problems, hasLength(1));
      expect(dataset.problems.single.id, 'sum-2025');
      expect(dataset.filteredByCutoff, 1);
      expect(dataset.skippedMalformed, 1);
      expect(dataset.cutoffDate, '2025-01-01');
    });

    test('tanpa cutoff semua soal lolos', () async {
      final path = writeDataset('nocut.jsonl', [
        {
          'id': 'a',
          'question': 'Soal A.',
          'release_date': '2024-01-01',
          'tests': [
            {'input': '', 'expected_output': 'x'},
          ],
        },
      ]);
      final dataset = await parseCodebenchFile(path);
      expect(dataset.problems, hasLength(1));
      expect(dataset.filteredByCutoff, 0);
    });

    test('file tidak ada -> ArgumentError', () async {
      await expectLater(
        parseCodebenchFile('${temp!.path}/tidak-ada.jsonl'),
        throwsArgumentError,
      );
    });

    test('cutoff tidak valid -> ArgumentError', () async {
      final path = writeDataset('any.jsonl', [
        {
          'id': 'a',
          'question': 'Soal A.',
          'release_date': '2024-01-01',
          'tests': [
            {'input': '', 'expected_output': 'x'},
          ],
        },
      ]);
      await expectLater(
        parseCodebenchFile(path, cutoffDate: 'bukan-tanggal'),
        throwsArgumentError,
      );
    });
  });

  group('extractCodeBlock', () {
    test('fence ber-tag dan tanpa tag', () {
      expect(
        extractCodeBlock('penjelasan\n```dart\nvoid main() {}\n```\nselesai'),
        'void main() {}',
      );
      expect(extractCodeBlock('```\nx=1\n```'), 'x=1');
    });

    test('tanpa fence: seluruh teks di-trim', () {
      expect(extractCodeBlock('  void main() {}  '), 'void main() {}');
    });
  });

  group('runCodebenchProgram', () {
    test('program membaca stdin dan mencetak output', () async {
      final run = await runCodebenchProgram(
        "import 'dart:io'; void main() { final l = stdin.readLineSync()!; print(l.toUpperCase()); }",
        'halo',
      );
      expect(run.succeeded, isTrue);
      expect(run.stdout.trim(), 'HALO');
    });

    test('program infinite loop -> timeout fail-closed', () async {
      final run = await runCodebenchProgram(
        'void main() { while (true) {} }',
        '',
        timeout: const Duration(seconds: 3),
      );
      expect(run.timedOut, isTrue);
      expect(run.succeeded, isFalse);
    });
  });

  group('runCodebenchHarness — skenario', () {
    test('execution: kode dataset dijalankan tanpa LLM', () async {
      final path = writeDataset('exec.jsonl', [
        {
          'id': 'exec-ok',
          'question': 'Cetak input dua kali.',
          'release_date': '2025-06-01',
          'code':
              'import "dart:io"; void main() { final l = stdin.readLineSync()!; print(l * 2); }',
          'tests': [
            {'input': 'ab', 'expected_output': 'abab'},
          ],
        },
        {
          'id': 'exec-bad',
          'question': 'Kode salah.',
          'release_date': '2025-06-01',
          'code': 'void main() { print("salah"); }',
          'tests': [
            {'input': '', 'expected_output': 'benar'},
          ],
        },
      ]);
      final report = await runCodebenchHarness(
        rt!,
        datasetPath: path,
        scenarios: const ['execution'],
        chat: (_) async => throw StateError('execution tidak boleh pakai LLM'),
      );
      final exec = report['scenarios']['execution'] as Map;
      expect(exec['total'], 2);
      expect(exec['passed'], 1);
      expect(report['gate_passed'], isFalse);
    });

    test('generation: LLM menghasilkan kode benar -> pass', () async {
      final path = writeDataset('gen.jsonl', [
        {
          'id': 'gen-ok',
          'question': 'Cetak input dua kali.',
          'release_date': '2025-06-01',
          'tests': [
            {'input': 'ab', 'expected_output': 'abab'},
          ],
        },
      ]);
      final report = await runCodebenchHarness(
        rt!,
        datasetPath: path,
        scenarios: const ['generation'],
        chat: cannedChat([
          '```dart\nimport "dart:io"; void main() { final l = stdin.readLineSync()!; print(l * 2); }\n```',
        ]),
      );
      final gen = report['scenarios']['generation'] as Map;
      expect(gen['passed'], 1);
      expect(report['gate_passed'], isTrue);
    });

    test('self_repair: respons pertama gagal, perbaikan berhasil', () async {
      final path = writeDataset('repair.jsonl', [
        {
          'id': 'fix-ok',
          'question': 'Cetak input dua kali.',
          'release_date': '2025-06-01',
          'tests': [
            {'input': 'ab', 'expected_output': 'abab'},
          ],
        },
      ]);
      final report = await runCodebenchHarness(
        rt!,
        datasetPath: path,
        scenarios: const ['self_repair'],
        repairRounds: 1,
        chat: cannedChat([
          '```dart\nvoid main() { print("salah"); }\n```',
          '```dart\nimport "dart:io"; void main() { final l = stdin.readLineSync()!; print(l * 2); }\n```',
        ]),
      );
      final repair = report['scenarios']['self_repair'] as Map;
      expect(repair['passed'], 1);
      final entry = (report['entries'] as List)
          .map((e) => e as Map)
          .singleWhere((e) => e['scenario'] == 'self_repair');
      expect(entry['repair_rounds'], 1);
      expect(report['gate_passed'], isTrue);
    });

    test('self_repair: perbaikan tetap gagal -> reasons memuat kegagalan test',
        () async {
      final path = writeDataset('repair-fail.jsonl', [
        {
          'id': 'fix-bad',
          'question': 'Cetak input dua kali.',
          'release_date': '2025-06-01',
          'tests': [
            {'input': 'ab', 'expected_output': 'abab'},
          ],
        },
      ]);
      final report = await runCodebenchHarness(
        rt!,
        datasetPath: path,
        scenarios: const ['self_repair'],
        repairRounds: 1,
        chat: cannedChat([
          '```dart\nvoid main() { print("x"); }\n```',
          '```dart\nvoid main() { print("y"); }\n```',
        ]),
      );
      final entry = (report['entries'] as List)
          .map((e) => e as Map)
          .singleWhere((e) => e['scenario'] == 'self_repair');
      expect(entry['passed'], isFalse);
      expect((entry['reasons'] as List), isNotEmpty);
      expect(report['gate_passed'], isFalse);
    });

    test('test_prediction: LLM memprediksi output', () async {
      final path = writeDataset('predict.jsonl', [
        {
          'id': 'pred-ok',
          'question': 'Prediksi output.',
          'release_date': '2025-06-01',
          'code': 'void main() { print(6 * 7); }',
          'tests': [
            {'input': '', 'expected_output': '42'},
          ],
        },
      ]);
      final ok = await runCodebenchHarness(
        rt!,
        datasetPath: path,
        scenarios: const ['test_prediction'],
        chat: cannedChat(['42']),
      );
      expect(ok['scenarios']['test_prediction']['passed'], 1);

      final bad = await runCodebenchHarness(
        rt!,
        datasetPath: path,
        scenarios: const ['test_prediction'],
        chat: cannedChat(['empat puluh dua']),
      );
      expect(bad['scenarios']['test_prediction']['passed'], 0);
    });

    test('laporan memuat statistik kontaminasi + luaran --out', () async {
      final path = writeDataset('stats.jsonl', [
        {
          'id': 'st',
          'question': 'Cetak input dua kali.',
          'release_date': '2025-06-01',
          'tests': [
            {'input': 'ab', 'expected_output': 'abab'},
          ],
        },
        {
          'id': 'st-old',
          'question': 'Lama.',
          'release_date': '2023-01-01',
          'tests': [
            {'input': '', 'expected_output': 'x'},
          ],
        },
      ]);
      final outPath = p.join(temp!.path, 'report.json');
      final report = await runCodebenchHarness(
        rt!,
        datasetPath: path,
        cutoffDate: '2025-01-01',
        scenarios: const ['execution'],
        outPath: outPath,
        chat: (_) async => const CodebenchChatResult(text: ''),
      );
      expect(report['filtered_out_by_cutoff'], 1);
      expect(report['problems_total'], 1);
      expect(File(outPath).existsSync(), isTrue);
      final persisted = jsonDecode(File(outPath).readAsStringSync()) as Map;
      expect(persisted['scenario'], 'codebench');
    });
  });
}
