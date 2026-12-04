import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// tau2 user simulator LLM (docs/24): kasus dengan `user_instructions`
/// dimainkan simulator (protokol resmi tau2-bench), grading tetap
/// deterministik. Test offline: responder user di-inject deterministik,
/// agen memakai provider mock. Plus ekspor submission leaderboard gaya
/// HAL (`hal_export.dart`).
void main() {
  late Directory temp;
  late TikoRuntime runtime;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko_tau2_sim_');
    final config = File('${temp.path}/agent.yaml');
    await config.writeAsString('''
providers:
  chat:
    mock:
      type: mock
      scenario: single_tool
''');
    runtime = await TikoRuntime.create(configPath: config.path);
  });

  tearDown(() async {
    await runtime.events.close();
    await temp.delete(recursive: true);
  });

  Tau2Case simCase() => const Tau2Case(
        caseId: 'sim-1',
        policy: 'Panggil tool datetime sebelum menjawab.',
        userTurns: ['tidak dipakai di mode simulator'],
        expectedActions: ['datetime'],
        simulatorInstructions:
            'Anda pelanggan yang ingin tahu waktu saat ini, lalu berterima kasih.',
      );

  test('SIM-1: simulator memainkan user, agen memanggil tool, done menghentikan',
      () async {
    final seen = <List<Map<String, String>>>[];
    final run = await runTau2CaseWithUserSimulator(
      runtime,
      simCase(),
      userChat: (messages) async {
        seen.add(messages);
        if (messages.length <= 1) return 'Jam berapa sekarang?';
        return 'Terima kasih, sudah jelas. [DONE]';
      },
    );

    // Turn 1: user bertanya; panggilan ke-2 hanya memuat [DONE] → berhenti.
    expect(run.turns, 1);
    expect(run.calledTools, contains('datetime'));
    // Dialog yang dilihat simulator: system + user + assistant.
    expect(seen.last.length, 3);
    expect(seen.last.first['role'], 'system');
    expect(seen.last.first['content'], contains('Instruksi user'));
    expect(seen.last.first['content'], contains('[DONE]'));
  });

  test('SIM-2: tanpa sinyal done berhenti di maxTurns', () async {
    final run = await runTau2CaseWithUserSimulator(
      runtime,
      simCase(),
      userChat: (messages) async => 'Masih ada pertanyaan lagi',
      maxTurns: 3,
    );
    expect(run.turns, 3);
  });

  test('SIM-3: balasan simulator kosong menghentikan dialog', () async {
    final run = await runTau2CaseWithUserSimulator(
      runtime,
      simCase(),
      userChat: (messages) async => '   ',
      maxTurns: 5,
    );
    expect(run.turns, 0);
  });

  test('SIM-4: parseTau2Cases membaca user_instructions (mode simulator)',
      () async {
    final path = '${temp.path}/tau2-sim.jsonl';
    await File(path).writeAsString([
      jsonEncode({
        'case_id': 'sim-1',
        'policy': 'Panggil datetime.',
        'user_turns': ['fallback'],
        'expected_actions': ['datetime'],
        'user_instructions': 'Pelanggan bertanya waktu.',
      }),
      jsonEncode({
        'case_id': 'scripted-1',
        'user_turns': ['cek waktu'],
        'expected_actions': ['datetime'],
      }),
    ].join('\n'));

    final cases = parseTau2Cases(File(path).readAsStringSync());
    expect(cases, hasLength(2));
    expect(cases[0].simulatorInstructions, isNotEmpty);
    expect(cases[1].simulatorInstructions, isEmpty);

    final report = await const BenchmarkSuite(
      tau2UserChat: _scriptedUserChat,
    ).run(
      runtime,
      BenchmarkSuiteConfig(tau2ScriptPath: path),
    );

    expect(report.tau2, isNotNull);
    expect(report.tau2!['total'], 2);
    expect(report.tau2!['llm_simulator_cases'], 1);
    final entries = report.tau2!['entries'] as List;
    expect((entries[0] as Map)['mode'], 'llm_simulator');
    expect((entries[1] as Map)['mode'], 'scripted');
    expect(report.tau2!['action_match_rate'], 100.0,
        reason: 'mock single_tool memanggil datetime tiap turn');
  });

  test('HAL-1: buildLeaderboardSubmission membawa provenance jujur', () {
    final submission = buildLeaderboardSubmission(
      model: 'test-model',
      entries: const [
        LeaderboardEntry(
          benchmark: 'gaia-style',
          metric: 'exact_match',
          score: 50,
          n: 2,
        ),
      ],
      label: 'unit-test',
      provenance: {'commit': 'abc123'},
    );
    expect(submission['format'], 'leaderboard-submission');
    expect(submission['model'], 'test-model');
    expect(submission['entries'], hasLength(1));
    expect((submission['entries'] as List).first['self_reported'], isTrue);
    expect(submission['provenance']['independent'], isFalse);
    expect(submission['provenance']['commit'], 'abc123');
  });

  test('HAL-2: benchmarkSuiteToLeaderboardEntries memetakan skor section',
      () async {
    final path = '${temp.path}/tau2-hal.jsonl';
    await File(path).writeAsString([
      jsonEncode({
        'case_id': 't1',
        'user_turns': ['cek waktu'],
        'expected_actions': ['datetime'],
        'expected_answer': '2026-11-04T10:00:00Z',
      }),
    ].join('\n'));
    final gaiaPath = '${temp.path}/gaia.jsonl';
    await File(gaiaPath).writeAsString([
      jsonEncode({
        'task_id': 'g1',
        'question': 'berapa jumlah total 3 + 9?',
        'final_answer': '12',
        'level': 1,
      }),
    ].join('\n'));

    final report = await const BenchmarkSuite().run(
      runtime,
      BenchmarkSuiteConfig(tau2ScriptPath: path, gaiaTasksPath: gaiaPath),
    );
    final entries = benchmarkSuiteToLeaderboardEntries(report);
    final benchmarks = entries.map((e) => e.benchmark).toSet();
    expect(benchmarks, containsAll(['gaia-style', 'tau2-style']));
    for (final e in entries) {
      expect(e.score, inInclusiveRange(0, 100));
    }
  });

  test('HAL-3: codebenchToLeaderboardEntries', () {
    expect(codebenchToLeaderboardEntries({}), isEmpty);
    final entries = codebenchToLeaderboardEntries({'score': 75.0, 'total': 4});
    expect(entries, hasLength(1));
    expect(entries.first.benchmark, 'livecodebench-style');
    expect(entries.first.score, 75.0);
    expect(entries.first.n, 4);
  });
}

Future<String> _scriptedUserChat(List<Map<String, String>> messages) async {
  if (messages.length <= 1) return 'Jam berapa sekarang?';
  return 'Sudah jelas, terima kasih. [DONE]';
}
