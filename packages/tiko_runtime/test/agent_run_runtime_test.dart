import 'dart:io';

import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  test(
    'chat runs persist and replay links the new run to its source',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'tiko_agent_run_runtime_',
      );
      final config = File('${temp.path}/agent.yaml');
      await config.writeAsString('''
workspace: ${temp.path}
storage:
  data_dir: ${temp.path}/data
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
agent:
  plan_execute: true
''');
      final runtime = await TikoRuntime.create(configPath: config.path);
      addTearDown(() async {
        await runtime.close();
        await temp.delete(recursive: true);
      });

      final result = await runtime.chatWithStatus('hello durable run');
      expect(result.success, isTrue);
      final runs = runtime.agentRuns.all();
      final original = runs.singleWhere(
        (run) => run['input'] == 'hello durable run',
      );
      expect(original['kind'], 'chat');
      expect(original['status'], 'completed');

      final replay = await runtime.replayAgentRun(original['id'] as String);
      expect(replay.success, isTrue);
      final replayed = runtime.agentRuns.all().singleWhere(
        (run) => run['replay_of'] == original['id'],
      );
      expect(replayed['input'], 'hello durable run');
      expect(replayed['status'], 'completed');

      await runtime.governance.recordEvaluation(
        suite: 'golden',
        status: 'pass',
        actor: 'test',
        score: 100,
      );
      final evaluations =
          runtime.agentReliabilitySnapshot()['evaluations'] as List;
      expect(evaluations.single['suite'], 'golden');
      expect(evaluations.single['score'], 100);
    },
  );

  test('plan resume uses the durable checkpoint without replanning', () async {
    final temp = await Directory.systemTemp.createTemp(
      'tiko_agent_plan_resume_',
    );
    final config = File('${temp.path}/agent.yaml');
    await config.writeAsString('''
workspace: ${temp.path}
storage:
  data_dir: ${temp.path}/data
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
agent:
  plan_execute: true
''');
    final runtime = await TikoRuntime.create(configPath: config.path);
    addTearDown(() async {
      await runtime.close();
      await temp.delete(recursive: true);
    });
    final first = const PlanStep(index: 1, text: 'finished step');
    final second = const PlanStep(index: 2, text: 'remaining step');
    final state = PlanExecutePipelineState(
      goal: ' durable goal ',
      steps: [first, second],
      outcomes: [PlanStepOutcome(step: first, done: true, skipped: false)],
      superseded: const [],
      nextStep: 1,
      replans: 0,
      verification: '',
    );
    await runtime.agentRuns.create(
      id: 'plan-resume-1',
      sessionId: 'cli:default',
      channel: 'cli',
      input: ' durable goal ',
      kind: 'plan_execute',
      checkpoint: state.toJson(),
    );

    final result = await runtime.resumeAgentRun('plan-resume-1');
    expect(result.success, isTrue);
    final saved = runtime.agentRun('plan-resume-1')!;
    expect(saved['status'], 'completed');
    expect(saved['checkpoint']['next_step'], 2);

    await runtime.agentRuns.create(
      id: 'plan-invalid-1',
      sessionId: 'cli:default',
      channel: 'cli',
      input: 'invalid checkpoint',
      kind: 'plan_execute',
      checkpoint: {'steps': 'not-a-list'},
    );
    final invalid = await runtime.resumeAgentRun('plan-invalid-1');
    expect(invalid.success, isFalse);
    expect(invalid.text, contains('tidak lengkap'));
    expect(runtime.agentRun('plan-invalid-1')!['status'], 'failed');
  });

  test('resume is rejected when the durable run store is unreadable', () async {
    final temp = await Directory.systemTemp.createTemp(
      'tiko_agent_run_unreadable_',
    );
    final runsFile = File('${temp.path}/data/agentic/runs.json');
    await runsFile.parent.create(recursive: true);
    await runsFile.writeAsString('not-json');
    final config = File('${temp.path}/agent.yaml');
    await config.writeAsString('''
workspace: ${temp.path}
storage:
  data_dir: ${temp.path}/data
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
''');
    final runtime = await TikoRuntime.create(configPath: config.path);
    addTearDown(() async {
      await runtime.close();
      await temp.delete(recursive: true);
    });

    expect(runtime.agentRuns.loadError, isNotNull);
    await expectLater(
      runtime.resumeAgentRun('missing-run'),
      throwsA(
        isA<StateError>().having(
          (error) => '$error',
          'message',
          contains('resume ditolak fail-closed'),
        ),
      ),
    );
    await expectLater(
      runtime.replayAgentRun('missing-run'),
      throwsA(
        isA<StateError>().having(
          (error) => '$error',
          'message',
          contains('replay ditolak'),
        ),
      ),
    );
  });
}
