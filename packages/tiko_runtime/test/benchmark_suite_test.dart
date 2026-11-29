import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// Benchmark internal (docs/19 §5 item 5) — aggregator `BenchmarkSuite`:
/// SWE-bench subset + tool-use (API-Bank) + RAG golden Q&A dalam satu
/// laporan. Test deterministik tanpa jaringan, fixture mini in-repo.
void main() {
  late Directory temp;
  late TikoRuntime runtime;
  late String swebenchPath;
  late String apibankPath;
  late String ragPath;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko_bench_suite_');
    final config = File('${temp.path}/agent.yaml');
    await config.writeAsString('''
providers:
  chat:
    mock:
      type: mock
      scenario: single_tool
''');
    runtime = await TikoRuntime.create(configPath: config.path);

    swebenchPath = '${temp.path}/swebench.jsonl';
    await File(swebenchPath).writeAsString([
      jsonEncode({
        'instance_id': 'tiko__bench-1',
        'problem_statement': 'perbaiki bug datetime pada modul waktu',
        'repo': 'tiko/bench',
      }),
      '',
    ].join('\n'));

    apibankPath = '${temp.path}/apibank.jsonl';
    await File(apibankPath).writeAsString([
      jsonEncode({
        'id': 'apibank-dt-1',
        'query': 'Jam berapa sekarang?',
        'api_docs': [
          {'name': 'datetime', 'description': 'waktu saat ini'},
        ],
        'expected_calls': [
          {'name': 'datetime'},
        ],
      }),
    ].join('\n'));

    final libUri = await Isolate.resolvePackageUri(
      Uri.parse('package:agent_memory/agent_memory.dart'),
    );
    ragPath =
        '${File.fromUri(libUri!).parent.path}/../test/fixtures/rag_benchmark.json';
  });

  tearDown(() async {
    await runtime.events.close();
    await temp.delete(recursive: true);
  });

  test('BENCH-1: laporan gabungan tiga section + summary benar', () async {
    final report = await const BenchmarkSuite().run(
      runtime,
      BenchmarkSuiteConfig(
        label: 'suite-full',
        swebenchDatasetPath: swebenchPath,
        apibankJsonlPath: apibankPath,
        ragFixturePath: ragPath,
      ),
    );

    expect(report.sectionsRun, ['swebench', 'tool_use', 'rag_golden']);
    expect(report.errors, isEmpty);

    expect(report.swebenchScore, isNotNull);
    expect(report.swebench!['total'], 1);
    expect(report.swebench!['gate_passed'], isTrue,
        reason: 'mock single_tool harus sukses');

    expect(report.toolUse, isNotNull);
    expect(report.toolUse!.results, hasLength(1));
    expect(report.toolUse!.toolPrecisionRate, 1.0,
        reason: 'mock single_tool memanggil datetime');

    expect(report.rag, isNotNull);
    expect(report.rag!.totalCases, 10);
    expect(report.rag!.recallAtK, greaterThanOrEqualTo(0.75));
    expect(report.rag!.precisionAtK, greaterThanOrEqualTo(0.5));

    final json = report.toJson();
    expect(json['scenario'], 'benchmark-suite');
    final summary = json['summary'] as Map<String, dynamic>;
    expect(summary['swebench_score'], isA<num>());
    expect(summary['tool_precision_rate'], 1.0);
    expect(summary['rag_recall_at_k'], isA<num>());
  });

  test('BENCH-2: markdown memuat header ketiga section', () async {
    final report = await const BenchmarkSuite().run(
      runtime,
      BenchmarkSuiteConfig(
        label: 'suite-md',
        swebenchDatasetPath: swebenchPath,
        apibankJsonlPath: apibankPath,
        ragFixturePath: ragPath,
      ),
    );
    final md = report.toMarkdown();
    expect(md, contains('# Benchmark suite — suite-md'));
    expect(md, contains('## SWE-bench subset'));
    expect(md, contains('## Tool-use (API-Bank)'));
    expect(md, contains('## RAG golden Q&A'));
  });

  test('BENCH-3: tanpa dataset apa pun → ArgumentError', () async {
    await expectLater(
      const BenchmarkSuite().run(runtime, const BenchmarkSuiteConfig()),
      throwsArgumentError,
    );
  });

  test('BENCH-4: satu dataset invalid → fail-soft, section lain tetap jalan',
      () async {
    final missing = '${temp.path}/tidak-ada.jsonl';
    final report = await const BenchmarkSuite().run(
      runtime,
      BenchmarkSuiteConfig(
        label: 'suite-failsoft',
        apibankJsonlPath: missing,
        ragFixturePath: ragPath,
      ),
    );
    expect(report.sectionsRun, ['rag_golden']);
    expect(report.toolUse, isNull);
    expect(report.errors['tool_use'], isNotNull);
    expect(report.rag, isNotNull);
    expect(report.toJson()['errors'], isA<Map>());
  });

  test('SUITE-5: gerbang regresi pasca-training — metrik turun/section hilang → gate gagal', () {
    final current = {
      'label': 'post-training',
      'run_at': '2026-11-30T02:00:00Z',
      'scenario': 'benchmark-suite',
      'sections_run': ['swebench', 'tool_use'],
      'summary': {
        'swebench_score': 80.0,
        'tool_precision_rate': 0.9,
      },
    };
    final baselineBetter = {
      ...current,
      'label': 'pre-training',
      'sections_run': ['swebench', 'tool_use', 'rag_golden'],
      'summary': {
        'swebench_score': 90.0,
        'tool_precision_rate': 0.85,
      },
    };

    final regressed = compareSuiteReports(
      current: current,
      baseline: baselineBetter,
    );
    expect(regressed['regressed'], ['swebench_score']);
    expect(regressed['improved'], ['tool_precision_rate']);
    expect(regressed['missing_sections'], ['rag_golden']);
    expect(regressed['gate_passed'], isFalse);

    final ok = compareSuiteReports(
      current: {
        ...current,
        'sections_run': baselineBetter['sections_run'],
        'summary': {
          'swebench_score': 95.0,
          'tool_precision_rate': 0.95,
          'rag_precision_at_k': 0.8,
        },
      },
      baseline: baselineBetter,
    );
    expect(ok['gate_passed'], isTrue, reason: 'semua metrik naik/datar');
  });
}
