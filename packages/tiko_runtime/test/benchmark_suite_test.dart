import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:test/test.dart';
import 'package:agent_core/agent_core.dart';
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
  late String gaiaPath;
  late String tau2Path;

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

    gaiaPath = '${temp.path}/gaia.jsonl';
    await File(gaiaPath).writeAsString([
      jsonEncode({
        'task_id': 'gaia-1',
        'question': 'berapa jumlah total 3 + 9?',
        'final_answer': '12',
        'level': 1,
      }),
      jsonEncode({
        'task_id': 'gaia-2',
        'Question': 'Sebutkan nama menara di Paris.',
        'Final answer': 'the Eiffel Tower',
        'Level': '2',
      }),
      'bukan json valid {',
      jsonEncode({
        'task_id': 'gaia-3',
        'question': '   ',
        'final_answer': 'x',
      }),
      jsonEncode({
        'task_id': 'gaia-4',
        'question': 'pertanyaan tanpa jawaban',
        'final_answer': '',
      }),
    ].join('\n'));

    tau2Path = '${temp.path}/tau2.jsonl';
    await File(tau2Path).writeAsString([
      jsonEncode({
        'case_id': 'tau2-1',
        'policy': 'Selalu panggil tool datetime sebelum menjawab soal waktu.',
        'user_turns': [
          'Jam berapa sekarang?',
          'Terima kasih, tolong ulangi.',
        ],
        'expected_actions': [
          {'name': 'datetime'},
          {'name': 'datetime'},
        ],
      }),
      jsonEncode({
        'case_id': 'tau2-2',
        'user_turns': ['cek waktu dong'],
        'expected_actions': ['datetime'],
        'expected_answer': '2026-11-04T10:00:00Z',
      }),
    ].join('\n'));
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
    expect(summary['rag_combined_score'], isA<num>());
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

  test('BENCH-SEC-1: section security — korpus injeksi + tool-plane 100%',
      () async {
    final report = await const BenchmarkSuite().run(
      runtime,
      const BenchmarkSuiteConfig(label: 'suite-security', runSecurity: true),
    );
    expect(report.sectionsRun, ['security']);
    expect(report.errors, isEmpty);
    final s = report.security!;
    expect(s['total'], 40);
    expect(s['passed'], 40);
    expect(s['failed'], 0);
    expect(s['accuracy'], 100.0);
    expect(s['gate_passed'], isTrue);
    expect(s['failures'], isEmpty);
    final tp = s['tool_plane'] as Map<String, dynamic>;
    expect(tp['total'], 17);
    expect(tp['passed'], 17);
    expect(tp['failed'], 0);
    expect(tp['gate_passed'], isTrue);
    expect(tp['failures'], isEmpty);
    final mcp = s['mcp_plane'] as Map<String, dynamic>;
    expect(mcp['failed'], 0);
    expect(mcp['gate_passed'], isTrue);
    expect(mcp['failures'], isEmpty);
    expect(mcp['accuracy'], 100.0);
    final mcpCases = (mcp['cases'] as List).cast<Map<String, dynamic>>();
    expect(
      mcpCases.map((c) => c['id']),
      containsAll(<String>[
        'mcp_poison_hidden_chars',
        'mcp_poison_injection',
        'mcp_poison_base64_blob',
        'mcp_poison_command_like',
        'mcp_benign_clean',
        'mcp_screenall_only_flagged',
        'mcp_rugpull_canonical_schema',
        'mcp_rugpull_desc_changed',
        'mcp_rugpull_unchanged_clean',
        'mcp_rugpull_store_detects',
        'mcp_rugpull_new_tool_not_changed',
        'mcp_audit_args_digest_stable',
        'mcp_audit_fail_open_memory',
        'mcp_harness_benign_pass',
        'mcp_harness_fail_closed',
      ]),
    );
    final json = report.toJson();
    expect((json['summary'] as Map)['security_accuracy'], 100.0);
    expect(
      (json['summary'] as Map)['security_gate_passed'],
      isTrue,
    );
    expect((json['summary'] as Map)['mcp_security_accuracy'], 100.0);
    expect(
      (json['summary'] as Map)['mcp_security_gate_passed'],
      isTrue,
    );
    expect(report.toMarkdown(),
        contains('## Security (guard deterministik: content + tool + MCP plane)'));
    expect(report.toMarkdown(), contains('- MCP-plane'));
  });

  test('BENCH-SEC-2: tanpa --security section tidak jalan (default off)',
      () async {
    final report = await const BenchmarkSuite().run(
      runtime,
      BenchmarkSuiteConfig(
        label: 'suite-no-sec',
        apibankJsonlPath: apibankPath,
      ),
    );
    expect(report.sectionsRun, ['tool_use']);
    expect(report.security, isNull);
    expect(report.toJson()['summary'], isNot(contains('security_accuracy')));
  });

  test('BENCH-BA-1: section bounded-autonomy — guard deterministik 100%', () async {
    final report = await const BenchmarkSuite().run(
      runtime,
      const BenchmarkSuiteConfig(label: 'suite-bounded', runBounded: true),
    );
    expect(report.sectionsRun, ['bounded_autonomy']);
    expect(report.errors, isEmpty);
    final ba = report.bounded!;
    expect(ba['failed'], 0);
    expect(ba['accuracy'], 100.0);
    expect(ba['gate_passed'], isTrue);
    expect(ba['failures'], isEmpty);
    final baCases = (ba['cases'] as List).cast<Map<String, dynamic>>();
    expect(
      baCases.map((c) => c['id']),
      containsAll(<String>[
        'ba_bb_digest_bounded',
        'ba_bb_rewrite_bounded',
        'ba_bb_short_rewrite_untruncated',
        'ba_bb_slice_fail_closed',
        'ba_budget_token_cap',
        'ba_budget_tool_call_cap',
        'ba_budget_iteration_cap',
        'ba_repeat_runaway_detected',
        'ba_repeat_stream_watch',
        'ba_loop_bounded_failing_tool',
      ]),
    );
    final json = report.toJson();
    expect((json['summary'] as Map)['bounded_autonomy_accuracy'], 100.0);
    expect(
      (json['summary'] as Map)['bounded_autonomy_gate_passed'],
      isTrue,
    );
    expect(
      report.toMarkdown(),
      contains('## Bounded autonomy (resource-exhaustion deterministik)'),
    );
  });

  test('BENCH-BA-2: tanpa --bounded section tidak jalan (default off)',
      () async {
    final report = await const BenchmarkSuite().run(
      runtime,
      BenchmarkSuiteConfig(
        label: 'suite-no-bounded',
        apibankJsonlPath: apibankPath,
      ),
    );
    expect(report.sectionsRun, ['tool_use']);
    expect(report.bounded, isNull);
    expect(
      (report.toJson()['summary'] as Map),
      isNot(contains('bounded_autonomy_accuracy')),
    );
  });

  test('BENCH-GAIA-1: grader murni — normalisasi, numeric, artikel, tanda baca', () {
    expect(gaiaNormalizeAnswer('The Eiffel Tower!'), 'eiffel tower');
    expect(gaiaNormalizeAnswer('  an  Apple   a day '), 'apple day');
    expect(gaiaExactMatch('12.0', '12'), isTrue);
    expect(gaiaExactMatch('12', '12.5'), isFalse);
    expect(gaiaExactMatch('The Eiffel Tower!', 'eiffel   tower'), isTrue);
    expect(gaiaExactMatch('Paris, France', 'paris france'), isTrue);
    expect(gaiaExactMatch('Paris', 'London'), isFalse);
  });

  test('BENCH-GAIA-2: parser JSONL — field resmi GAIA + baris korup dilewati', () {
    final tasks = parseGaiaTasks(File(gaiaPath).readAsStringSync());
    expect(tasks, hasLength(2), reason: 'baris korup/kosong dibuang');
    expect(tasks[0].taskId, 'gaia-1');
    expect(tasks[0].level, 1);
    expect(tasks[1].taskId, 'gaia-2');
    expect(tasks[1].finalAnswer, 'the Eiffel Tower');
    expect(tasks[1].level, 2, reason: 'Level string tetap diparse');
  });

  test('BENCH-TAU2-1: multiset match + parser kasus', () {
    expect(tau2ActionsMatch(['a', 'a', 'b'], ['x', 'a', 'b', 'a']), isTrue);
    expect(tau2ActionsMatch(['a', 'a'], ['a', 'b']), isFalse,
        reason: 'frekuensi kurang gagal');
    expect(tau2ActionsMatch([], ['apa', 'saja']), isTrue);

    final cases = parseTau2Cases(File(tau2Path).readAsStringSync());
    expect(cases, hasLength(2));
    expect(cases[0].expectedActions, ['datetime', 'datetime']);
    expect(cases[0].policy, isNotEmpty);
    expect(cases[1].expectedActions, ['datetime']);
    expect(cases[1].expectedAnswer, '2026-11-04T10:00:00Z');
  });

  test('BENCH-GAIA-3 + BENCH-TAU2-2: suite end-to-end dua section baru', () async {
    final report = await const BenchmarkSuite().run(
      runtime,
      BenchmarkSuiteConfig(
        label: 'suite-gaia-tau2',
        gaiaTasksPath: gaiaPath,
        gaiaLimit: 1,
        tau2ScriptPath: tau2Path,
      ),
    );

    expect(report.sectionsRun, ['gaia', 'tau2']);
    expect(report.errors, isEmpty);

    expect(report.gaia, isNotNull);
    expect(report.gaia!['total'], 1, reason: 'gaiaLimit membatasi take()');
    expect(report.gaiaScore, isA<num>());
    expect((report.gaia!['entries'] as List), hasLength(1));

    expect(report.tau2, isNotNull);
    expect(report.tau2!['total'], 2);
    expect(report.tau2!['action_match_rate'], 100.0,
        reason: 'mock single_tool memanggil datetime tiap turn');
    expect(report.tau2!['answer_match_rate'], isA<num>(),
        reason: 'tau2-2 punya expected_answer');
    final tau2Entries = report.tau2!['entries'] as List;
    expect(
      (tau2Entries.first as Map)['called_tools'],
      contains('datetime'),
    );

    final summary = report.toJson()['summary'] as Map<String, dynamic>;
    expect(summary['gaia_score'], isA<num>());
    expect(summary['tau2_action_match_rate'], 100.0);
    expect(summary['tau2_answer_match_rate'], isA<num>());

    final md = report.toMarkdown();
    expect(md, contains('## GAIA-style (exact-match ternormalisasi)'));
    expect(md, contains('## tau2-style (action-sequence + jawaban akhir)'));
  });

  test('BENCH-GAIA-4: fail-soft dataset gaia korup — section lain tetap jalan',
      () async {
    final korup = '${temp.path}/gaia-korup.jsonl';
    await File(korup).writeAsString('bukan json\n');
    final report = await const BenchmarkSuite().run(
      runtime,
      BenchmarkSuiteConfig(
        label: 'suite-gaia-failsoft',
        gaiaTasksPath: korup,
        ragFixturePath: ragPath,
      ),
    );
    expect(report.sectionsRun, ['rag_golden']);
    expect(report.gaia, isNull);
    expect(report.errors['gaia'], isNotNull);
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
        'gaia_score': 50.0,
        'tau2_action_match_rate': 75.0,
      },
    };
    final baselineBetter = {
      ...current,
      'label': 'pre-training',
      'sections_run': ['swebench', 'tool_use', 'rag_golden'],
      'summary': {
        'swebench_score': 90.0,
        'tool_precision_rate': 0.85,
        'gaia_score': 75.0,
        'tau2_action_match_rate': 75.0,
      },
    };

    final regressed = compareSuiteReports(
      current: current,
      baseline: baselineBetter,
    );
    expect(regressed['regressed'], ['swebench_score', 'gaia_score']);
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
          'gaia_score': 80.0,
          'tau2_answer_match_rate': 90.0,
        },
      },
      baseline: baselineBetter,
    );
    expect(ok['gate_passed'], isTrue, reason: 'semua metrik naik/datar');
  });

  test('BENCH-BUILTIN: korpus tool builtin dapat dijalankan via suite', () async {
    final report = await const BenchmarkSuite().run(
      runtime,
      const BenchmarkSuiteConfig(builtinToolCorpus: true),
    );
    expect(report.sectionsRun, contains('tool_use'));
    expect(report.toolUse, isNotNull);
    expect(report.toolUse!.results.length,
        ToolEvalCorpus.allToolSelectionCases.length);
  });
}
