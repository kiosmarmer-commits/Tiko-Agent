import 'dart:io';

import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

EvalTaskSpec _task(String id, {List<String> contains = const []}) =>
    EvalTaskSpec(
      id: id,
      prompt: 'kerjakan $id',
      expectContains: contains,
      expectSuccess: true,
    );

AgentProgram _baseline() => AgentProgram(
      id: 'p1',
      name: 'baseline',
      systemPrompt: 'agent dasar',
      reason: 'baseline',
      toolFilter: const ['shell', 'read_file', 'write_file'],
    );

/// Runner stub deterministik: gagal bila program tidak membawa guard prompt
/// DAN task membutuhkan kehati-hatian; selain itu lulus.
ProgramTaskRunner _guardedRunner() => (program, task) async {
      final careful = program.systemPrompt.contains('Jawab hanya sesuai bukti');
      final needsCare = task.id == 't_risky';
      final success = !needsCare || careful;
      return ProgramTurnResult(
        success: success,
        output: success ? 'hasil benar' : 'jawaban salah',
        toolCalls: 1,
        tokensUsed: 100,
      );
    };

void main() {
  group('AgentProgramArchive (F30)', () {
    test('MS-1 roundtrip persist dan file korup mulai kosong', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_mas');
      final path = '${dir.path}/programs.json';
      final a = AgentProgramArchive(path: path);
      a.record(_baseline());
      a.record(AgentProgram(
        id: '',
        name: 'v',
        systemPrompt: 'x',
        reason: 'mutated',
        parentId: 'p1',
      ));
      final b = AgentProgramArchive(path: path)..load();
      expect(b.programs.length, 2);
      expect(b.programs.first.id, 'p1');
      expect(b.programs.last.reason, 'mutated');
      expect(b.programs.last.parentId, 'p1');

      File(path).writeAsStringSync('{{{ korup !!!');
      final corrupt = AgentProgramArchive(path: path)..load();
      expect(corrupt.programs, isEmpty);
      expect(() => corrupt.record(_baseline()), returnsNormally);
      await dir.delete(recursive: true);
    });

    test('MS-2 id monotonik tanpa pemakaian ulang + cap FIFO', () {
      final dir = Directory.systemTemp.createTempSync('tiko_mas');
      final a = AgentProgramArchive(
        path: '${dir.path}/programs.json',
        maxPrograms: 4,
      );
      final ids = <String>{};
      for (var i = 0; i < 10; i++) {
        final p = a.record(AgentProgram(
          id: '',
          name: 'v$i',
          systemPrompt: 'x',
          reason: 'mutated',
        ));
        expect(ids.contains(p.id), isFalse, reason: 'id duplikat ${p.id}');
        ids.add(p.id);
      }
      expect(a.programs.length, 4);
      expect(a.programs.first.name, 'v6', reason: 'FIFO membuang tertua');
      dir.deleteSync(recursive: true);
    });

    test('MS-3 updateMetrics memperbarui metrik program tersimpan', () {
      final dir = Directory.systemTemp.createTempSync('tiko_mas');
      final a = AgentProgramArchive(path: '${dir.path}/programs.json');
      final p = a.record(_baseline());
      final updated = AgentProgram(
        id: p.id,
        name: p.name,
        systemPrompt: p.systemPrompt,
        reason: p.reason,
        runs: 2,
        executions: 2,
        passes: 2,
        tokensTotal: 400,
        lastPassRate: 1.0,
      );
      expect(a.updateMetrics(p.id, updated: updated), isTrue);
      expect(a.get(p.id)!.meanPassRate, 1.0);
      expect(a.get(p.id)!.meanTokens, 200);
      expect(a.updateMetrics('ghost', updated: updated), isFalse);
      dir.deleteSync(recursive: true);
    });
  });

  group('MetaAgentSearch (F30)', () {
    test('MS-4 aturan penilaian task sama dengan eval gate F7', () {
      final t = const EvalTaskSpec(
        id: 'x',
        prompt: 'p',
        expectContains: ['ok'],
        expectNotContains: ['buruk'],
        minToolCalls: 1,
        maxTokens: 1000,
      );
      expect(
        agentProgramTaskPassed(t,
            success: true, output: 'hasil ok', toolCalls: 2, tokensUsed: 500),
        isTrue,
      );
      expect(
        agentProgramTaskPassed(t,
            success: false, output: 'ok', toolCalls: 2, tokensUsed: 500),
        isFalse,
      );
      expect(
        agentProgramTaskPassed(t,
            success: true, output: 'hasil saja', toolCalls: 2, tokensUsed: 500),
        isFalse,
      );
      expect(
        agentProgramTaskPassed(t,
            success: true, output: 'buruk ok', toolCalls: 2, tokensUsed: 500),
        isFalse,
      );
      expect(
        agentProgramTaskPassed(t,
            success: true, output: 'ok', toolCalls: 0, tokensUsed: 500),
        isFalse,
      );
      expect(
        agentProgramTaskPassed(t,
            success: true, output: 'ok', toolCalls: 2, tokensUsed: 2000),
        isFalse,
      );
    });

    test('MS-5 generasi pertama mengevaluasi baseline + varian bermutu',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_mas');
      final events = <String>[];
      final search = MetaAgentSearch(
        path: '${dir.path}/programs.json',
        baseline: _baseline(),
        runner: _guardedRunner(),
        tasks: [_task('t_ok'), _task('t_risky')],
        emitEvent: (type, data) => events.add(type),
      );
      final evaluated = await search.runGeneration();
      final base = search.archive.get('p1')!;
      expect(base.runs, 1,
          reason: 'baseline dievaluasi sekali di generasi pertama');
      expect(base.meanPassRate, closeTo(0.5, 1e-9));
      expect(evaluated.length, 2);
      expect(evaluated.every((p) => p.parentId == 'p1'), isTrue);
      expect(evaluated.every((p) => p.reason == 'mutated'), isTrue);
      expect(events, contains('agent_search.program_evaluated'));
      expect(events, contains('agent_search.generation'));
      await dir.delete(recursive: true);
    });

    test('MS-6 mutasi deterministik, rotasi antar generasi, skip tak relevan',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_mas');
      final search = MetaAgentSearch(
        path: '${dir.path}/programs.json',
        baseline: _baseline(),
        runner: _guardedRunner(),
        tasks: [_task('t_ok'), _task('t_risky')],
      );
      final round0 = await search.runGeneration();
      expect(round0.map((p) => p.note), ['narrow_tools', 'raise_iterations']);
      expect(round0[0].toolFilter, ['read_file', 'shell'],
          reason: 'tool terakhir (sorted) dibuang');
      final round1 = await search.runGeneration();
      expect(round1.map((p) => p.note), ['lower_tokens', 'prompt_guard']);
      final round2 = await search.runGeneration();
      expect(round2.map((p) => p.note), ['narrow_tools', 'raise_iterations'],
          reason: 'widen dilewati (allTools kosong) — digantikan strategi '
              'berikutnya dalam rotasi');

      final narrow = MetaAgentSearch(
        path: '${dir.path}/programs2.json',
        baseline: AgentProgram(
          id: 'p1',
          name: 'baseline',
          systemPrompt: 'agent dasar',
          reason: 'baseline',
          toolFilter: const ['shell'],
        ),
        runner: _guardedRunner(),
        tasks: [_task('t_ok')],
      );
      final skipped = await narrow.runGeneration();
      expect(skipped.map((p) => p.note), contains('raise_iterations'),
          reason: 'narrow_tools tak relevan (1 tool) — dilewati');
      expect(skipped.map((p) => p.note), isNot(contains('narrow_tools')));
      await dir.delete(recursive: true);
    });

    test('MS-7 prompt_guard memperbaiki task berisiko → juara ditemukan',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_mas');
      final search = MetaAgentSearch(
        path: '${dir.path}/programs.json',
        baseline: _baseline(),
        runner: _guardedRunner(),
        tasks: [_task('t_ok'), _task('t_risky')],
        minSamples: 1,
      );
      await search.runGeneration();
      await search.runGeneration();
      final champ = search.champion();
      expect(champ, isNotNull);
      expect(champ!.meanPassRate, greaterThan(0.5));
      expect(
        champ.systemPrompt.contains('Jawab hanya sesuai bukti'),
        isTrue,
        reason: 'juara harus varian bermutasi yang menambal kegagalan',
      );
      expect(search.champion(minSamples: 99), isNull,
          reason: 'gerbang minSamples dituruti');
      await dir.delete(recursive: true);
    });

    test('MS-8 champion fail-closed: tanpa bukti lebih baik → null',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_mas');
      final search = MetaAgentSearch(
        path: '${dir.path}/programs.json',
        baseline: _baseline(),
        runner: (program, task) async => const ProgramTurnResult(
          success: true,
          output: 'hasil benar',
          toolCalls: 1,
          tokensUsed: 100,
        ),
        tasks: [_task('t_ok'), _task('t_risky')],
        minImprovement: 0.05,
      );
      await search.runGeneration();
      expect(search.champion(), isNull,
          reason: 'semua varian setara baseline — tanpa bukti lebih baik');
      await dir.delete(recursive: true);
    });

    test('MS-9 metrik persist antar restart dan juara tetap ditemukan',
        () async {
      final dir = await Directory.systemTemp.createTemp('tiko_mas');
      final path = '${dir.path}/programs.json';
      final search = MetaAgentSearch(
        path: path,
        baseline: _baseline(),
        runner: _guardedRunner(),
        tasks: [_task('t_ok'), _task('t_risky')],
        minSamples: 1,
      );
      await search.runGeneration();
      await search.runGeneration();
      expect(search.champion(), isNotNull);

      final revived = MetaAgentSearch(
        path: path,
        baseline: _baseline(),
        runner: _guardedRunner(),
        tasks: [_task('t_ok'), _task('t_risky')],
        minSamples: 1,
      );
      final champ = revived.champion();
      expect(champ, isNotNull);
      expect(champ!.runs, greaterThanOrEqualTo(1));
      expect(revived.archive.get('p1')!.runs, 1,
          reason: 'metrik baseline terbaca dari disk');
      await dir.delete(recursive: true);
    });

    test('MS-10 report memuat baseline, juara, dan jumlah program', () async {
      final dir = await Directory.systemTemp.createTemp('tiko_mas');
      final search = MetaAgentSearch(
        path: '${dir.path}/programs.json',
        baseline: _baseline(),
        runner: _guardedRunner(),
        tasks: [_task('t_ok'), _task('t_risky')],
        minSamples: 1,
      );
      await search.runGeneration();
      await search.runGeneration();
      final report = search.report();
      expect(report['total_programs'], 5,
          reason: 'baseline + 2 varian per generasi × 2 generasi');
      expect((report['baseline'] as Map)['id'], 'p1');
      expect(report['champion'], isNotNull);
      await dir.delete(recursive: true);
    });
  });
}
