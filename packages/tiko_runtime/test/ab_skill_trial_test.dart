// Test A/B skill trial (docs/15 §33): harness interleaved deterministik,
// keputusan fail-closed (promote hanya dengan bukti), never-raises,
// report roundtrip, tool ab_skill_trial, dan gate di SelfLearningEngine.

import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

Skill _skill(String body) => Skill(
      slug: 'deploy-checklist',
      name: 'Deploy Checklist',
      description: 'Prosedur deploy produksi',
      body: body,
      status: SkillStatus.approved,
      version: 3,
    );

GoldenTask _task(String id, {double weight = 1.0}) => GoldenTask(
      id: id,
      input: 'deploy $id',
      answerContains: ['ok'],
      weight: weight,
    );

GoldenResult _result(String taskId, bool passed, {String detail = ''}) =>
    GoldenResult(
      taskId: taskId,
      passed: passed,
      score: passed ? 1 : 0,
      detail: detail,
    );

/// Evaluator stub deterministik: kandidat (body mengandung 'BARU') lulus di
/// tugas bernomor genap, incumbent lulus di tugas bernomor ganjil.
Future<List<GoldenResult>> _stubEval(
  List<GoldenTask> tasks,
  Skill variant,
) async {
  final isCandidate = variant.body.contains('BARU');
  return [
    for (final t in tasks)
      _result(
        t.id,
        isCandidate
            ? int.parse(t.id.split('-').last).isEven
            : int.parse(t.id.split('-').last).isOdd,
      ),
  ];
}

ToolContext _ctx() => ToolContext(
      session: Session(id: 's', channel: 'test', userKey: 'u'),
      workspacePath: Directory.systemTemp.path,
    );

void main() {
  group('AbSkillTrial harness', () {
    test('kandidat lebih baik → promote', () async {
      final tasks = [_task('t-0'), _task('t-2'), _task('t-4')];
      final report = await const AbSkillTrial().run(
        incumbent: _skill('LANGKAH LAMA'),
        candidateBody: 'LANGKAH BARU',
        tasks: tasks,
        evaluator: _stubEval,
      );
      expect(report.verdict, 'promote');
      expect(report.candidate.weightedRate, 1.0);
      expect(report.incumbent.weightedRate, 0.0);
      expect(report.slug, 'deploy-checklist');
    });

    test('kandidat lebih buruk → keep', () async {
      final tasks = [_task('t-1'), _task('t-3'), _task('t-5')];
      final report = await const AbSkillTrial().run(
        incumbent: _skill('LANGKAH LAMA'),
        candidateBody: 'LANGKAH BARU',
        tasks: tasks,
        evaluator: _stubEval,
      );
      expect(report.verdict, 'keep');
      expect(report.reason, contains('lebih buruk'));
    });

    test('setara dalam ambang → keep tanpa bukti', () async {
      Future<List<GoldenResult>> evalAll(
        List<GoldenTask> tasks,
        Skill variant,
      ) async =>
          [for (final t in tasks) _result(t.id, true)];
      final report = await const AbSkillTrial().run(
        incumbent: _skill('LANGKAH LAMA'),
        candidateBody: 'LANGKAH BARU',
        tasks: [_task('t-1'), _task('t-2'), _task('t-3')],
        evaluator: evalAll,
      );
      expect(report.verdict, 'keep');
      expect(report.reason, contains('tidak ada bukti'));
    });

    test('tugas kurang dari minTasks → inconclusive (fail-closed)', () async {
      final report = await const AbSkillTrial().run(
        incumbent: _skill('LANGKAH LAMA'),
        candidateBody: 'LANGKAH BARU',
        tasks: [_task('t-0'), _task('t-2')],
        evaluator: _stubEval,
      );
      expect(report.verdict, 'inconclusive');
      expect(report.reason, contains('sampel kurang'));
    });

    test('tugas kosong → inconclusive', () async {
      final report = await const AbSkillTrial().run(
        incumbent: _skill('LANGKAH LAMA'),
        candidateBody: 'LANGKAH BARU',
        tasks: const [],
        evaluator: _stubEval,
      );
      expect(report.verdict, 'inconclusive');
    });

    test('evaluator throw → dihitung gagal, never raises', () async {
      Future<List<GoldenResult>> boom(
        List<GoldenTask> tasks,
        Skill variant,
      ) async =>
          throw StateError('evaluator mati');
      final report = await const AbSkillTrial().run(
        incumbent: _skill('LANGKAH LAMA'),
        candidateBody: 'LANGKAH BARU',
        tasks: [_task('t-1'), _task('t-2'), _task('t-3')],
        evaluator: boom,
      );
      expect(report.verdict, 'keep');
      expect(report.incumbent.rawPassed, 0);
      expect(report.candidate.rawPassed, 0);
      expect(report.results.first.detail, contains('evaluator error'));
    });

    test('cap maxTasks + determinisme seed + interleave lengan', () async {
      final tasks = [for (var i = 0; i < 100; i++) _task('t-$i')];
      const cfg = AbTrialConfig(maxTasks: 10, seed: 7, repeats: 2);
      final a = await const AbSkillTrial().run(
        incumbent: _skill('LANGKAH LAMA'),
        candidateBody: 'LANGKAH BARU',
        tasks: tasks,
        evaluator: _stubEval,
        config: cfg,
      );
      final b = await const AbSkillTrial().run(
        incumbent: _skill('LANGKAH LAMA'),
        candidateBody: 'LANGKAH BARU',
        tasks: tasks,
        evaluator: _stubEval,
        config: cfg,
      );
      expect(a.tasks, 10);
      expect(b.verdict, a.verdict);
      expect(b.results.map((r) => '${r.arm}:${r.taskId}').toList(),
          a.results.map((r) => '${r.arm}:${r.taskId}').toList());
      final arms = a.results.map((r) => r.arm).toSet();
      expect(arms, containsAll(['incumbent', 'candidate']));
    });

    test('report roundtrip + save/load + korup → null', () async {
      final report = await const AbSkillTrial().run(
        incumbent: _skill('LANGKAH LAMA'),
        candidateBody: 'LANGKAH BARU',
        tasks: [_task('t-0'), _task('t-2'), _task('t-4')],
        evaluator: _stubEval,
      );
      final round = AbTrialReport.fromJson(report.toJson());
      expect(round.verdict, report.verdict);
      expect(round.candidate.weightedRate, report.candidate.weightedRate);

      final tmp = await Directory.systemTemp.createTemp('ab-trial-test');
      addTearDown(() => tmp.delete(recursive: true));
      final path = '${tmp.path}/ab_trials/deploy-checklist.json';
      report.save(path);
      expect(File(path).existsSync(), isTrue);
      expect(AbTrialReport.load(path)!.verdict, report.verdict);
      File(path).writeAsStringSync('{korup');
      expect(AbTrialReport.load(path), isNull);
    });

    test('event skill.ab_trial dipancarkan', () async {
      final emitted = <String>[];
      final bus = EventBus();
      final sub = bus.stream.listen((ev) {
        if (ev.type == 'skill.ab_trial') emitted.add(ev.type);
      });
      addTearDown(sub.cancel);
      await const AbSkillTrial().run(
        incumbent: _skill('LANGKAH LAMA'),
        candidateBody: 'LANGKAH BARU',
        tasks: [_task('t-0'), _task('t-2'), _task('t-4')],
        evaluator: _stubEval,
        events: bus,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(emitted, ['skill.ab_trial']);
    });
  });

  group('AbSkillTrialTool', () {
    test('verdict diteruskan + laporan disimpan', () async {
      final tmp = await Directory.systemTemp.createTemp('ab-trial-tool');
      addTearDown(() => tmp.delete(recursive: true));
      final tool = AbSkillTrialTool(
        runner: ({
          required slug,
          required candidateBody,
          required tasks,
          config = const AbTrialConfig(),
        }) async =>
            const AbSkillTrial().run(
          incumbent: _skill('LAMA'),
          candidateBody: candidateBody,
          tasks: tasks,
          evaluator: _stubEval,
        ),
        defaultGoldenDir: '${tmp.path}/golden',
        reportPath: '${tmp.path}/ab_trials/last_trial.json',
      );
      final r = await tool.run({
        'slug': 'deploy-checklist',
        'candidate_body': 'BARU',
        'tasks':
            '- id: t-0\n  input: deploy\n  answer_contains: [ok]\n- id: t-2\n  input: deploy\n  answer_contains: [ok]\n- id: t-4\n  input: deploy\n  answer_contains: [ok]',
      }, _ctx());
      expect(r.isError, isFalse);
      expect(r.content, contains('"verdict": "promote"'));
      expect(
        File('${tmp.path}/ab_trials/last_trial.json').existsSync(),
        isTrue,
      );
    });

    test('argumen kosong dan tanpa kasus → fail-closed', () async {
      final tmp = await Directory.systemTemp.createTemp('ab-trial-tool2');
      addTearDown(() => tmp.delete(recursive: true));
      final tool = AbSkillTrialTool(
        runner: ({
          required slug,
          required candidateBody,
          required tasks,
          config = const AbTrialConfig(),
        }) async =>
            throw StateError('tidak boleh terpanggil'),
        defaultGoldenDir: '${tmp.path}/golden',
        reportPath: '${tmp.path}/x.json',
      );
      final r1 = await tool.run({'slug': '', 'candidate_body': ''}, _ctx());
      expect(r1.isError, isTrue);
      final r2 = await tool.run({'slug': 'x', 'candidate_body': 'y'}, _ctx());
      expect(r2.isError, isTrue);
      expect(r2.content, contains('Tidak ada tugas golden'));
    });
  });

  group('Gate A/B di SelfLearningEngine', () {
    test("verdict 'keep' menolak kandidat perbaikan (fail-closed)", () async {
      final (engine, registry, temp) = await _engineWithGate();
      addTearDown(() => temp.delete(recursive: true));
      engine.recordSkillFeedback('deploy-checklist', positive: false);
      await engine.start();
      addTearDown(engine.stop);

      final ok = await _waitFor(
        () => registry.get('deploy-checklist')!.body.contains('LANGKAH BARU'),
      );
      expect(ok, isFalse,
          reason: 'kandidat yang dikalahkan incumbent tidak boleh dipasang');
      expect(registry.get('deploy-checklist')!.version, 3,
          reason: 'versi tidak boleh naik saat gate menolak');
    });
  });
}

const _oldBody = 'LANGKAH LAMA: jalankan deploy tanpa verifikasi.';

Future<(SelfLearningEngine, SkillRegistry, Directory)> _engineWithGate() async {
  final temp = await Directory.systemTemp.createTemp('tiko_ab_gate_');
  final skillsDir = '${temp.path}/skills';
  final skillDir = Directory('$skillsDir/deploy-checklist');
  await skillDir.create(recursive: true);
  await File('${skillDir.path}/SKILL.md').writeAsString('''
---
name: Deploy Checklist
description: Prosedur deploy produksi
version: 3
status: approved
---

$_oldBody
''');
  final registry = SkillRegistry()..register(_skill(_oldBody));
  final engine = SelfLearningEngine(
    llmProvider: _ScriptedImproveLlm('LANGKAH BARU: deploy dengan verifikasi.'),
    skillRegistry: registry,
    memoryStore: SafeMemoryStore(InMemoryStore()),
    sessionStore: FileSessionStore(path: '${temp.path}/sessions.json'),
    skillsDir: skillsDir,
    config: const SelfLearningConfig(
      improvementInterval: Duration(milliseconds: 20),
    ),
  );
  engine.abGate = (incumbent, candidateBody) async => AbTrialReport(
        slug: incumbent.slug,
        verdict: 'keep',
        reason: 'uji stub: kandidat kalah',
        incumbent: const AbVariantStats(
          runs: 3,
          rawPassed: 3,
          weightTotal: 3,
          weightPassed: 3,
        ),
        candidate: const AbVariantStats(
          runs: 3,
          rawPassed: 1,
          weightTotal: 3,
          weightPassed: 1,
        ),
        tasks: 3,
        repeats: 1,
        createdAt: DateTime.now().toUtc(),
      );
  return (engine, registry, temp);
}

Future<bool> _waitFor(bool Function() probe,
    {Duration timeout = const Duration(seconds: 5)}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (probe()) return true;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  return probe();
}

class _ScriptedImproveLlm implements LlmProvider {
  _ScriptedImproveLlm(this.body);

  final String body;

  @override
  String get id => 'scripted-improve';

  @override
  Capabilities get capabilities =>
      const Capabilities(toolCalling: false, streaming: true, maxContext: 8192);

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    yield LlmTextDelta(body);
    yield const LlmDone();
  }

  @override
  Future<List<double>> embed(String text) async => const [];
}
