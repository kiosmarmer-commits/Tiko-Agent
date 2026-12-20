import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

void main() {
  test(
    'run checkpoint, trace, guardrail, and evaluation survive reload',
    () async {
      final temp = await Directory.systemTemp.createTemp('tiko_agent_runs_');
      addTearDown(() => temp.delete(recursive: true));
      final path = p.join(temp.path, 'agentic', 'runs.json');
      final store = AgentRunStore(persistPath: path);
      await store.load();
      final run = await store.create(
        id: 'run-1',
        sessionId: 'session-1',
        channel: 'test',
        input: 'kerjakan tugas',
        kind: 'plan_execute',
        checkpoint: {'next_step': 0},
      );
      expect(run['status'], 'running');
      await store.addTrace('run-1', {
        'tool': 'datetime',
        'verdict': 'allowed',
        'is_error': false,
        'duration_ms': 4,
      });
      await store.setCheckpoint('run-1', {'next_step': 1});
      await store.addGuardrail('run-1', {
        'stage': 'tool',
        'action': 'confirm',
        'rule_id': 'TEST-001',
      });
      await store.addEvaluation('golden', {'score': 100, 'gate_passed': true});
      await store.finish(
        'run-1',
        success: true,
        tokensUsed: 12,
        toolCalls: 1,
        answer: 'selesai',
      );

      final reloaded = AgentRunStore(persistPath: path);
      await reloaded.load();
      final saved = reloaded.get('run-1')!;
      expect(saved['status'], 'completed');
      expect(saved['answer'], 'selesai');
      expect(saved['checkpoint']['next_step'], 1);
      expect((saved['traces'] as List).single['tool'], 'datetime');
      final snapshot = reloaded.snapshot();
      expect((snapshot['guardrails'] as List).single['rule_id'], 'TEST-001');
      expect((snapshot['evaluations'] as List).single['suite'], 'golden');
      expect(snapshot['persistence_error'], isNull);
    },
  );

  test(
    'trace history is bounded and invalid store is not overwritten',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'tiko_agent_runs_bound_',
      );
      addTearDown(() => temp.delete(recursive: true));
      final path = p.join(temp.path, 'runs.json');
      final store = AgentRunStore(persistPath: path, maxTracesPerRun: 2);
      await store.load();
      await store.create(
        id: 'run-1',
        sessionId: 's',
        channel: 'test',
        input: 'x',
      );
      for (var i = 0; i < 4; i++) {
        await store.addTrace('run-1', {'tool': 'tool-$i'});
      }
      expect((store.get('run-1')!['traces'] as List).length, 2);
      expect((store.get('run-1')!['traces'] as List).last['tool'], 'tool-3');

      final invalid = File(path);
      await invalid.writeAsString('not-json');
      final broken = AgentRunStore(persistPath: path);
      await broken.load();
      expect(broken.loadError, isNotNull);
      await expectLater(
        broken.create(id: 'run-2', sessionId: 's', channel: 'test', input: 'y'),
        throwsA(isA<StateError>()),
      );
      expect(broken.get('run-2'), isNull);
      expect(await invalid.readAsString(), 'not-json');
    },
  );

  test(
    'write failure is reported instead of returning a durable success',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'tiko_agent_runs_write_',
      );
      addTearDown(() => temp.delete(recursive: true));
      final blocker = File(p.join(temp.path, 'blocked'));
      await blocker.writeAsString('not-a-directory');
      final store = AgentRunStore(
        persistPath: p.join(blocker.path, 'nested', 'runs.json'),
      );
      await store.load();

      await expectLater(
        store.create(
          id: 'run-write-failure',
          sessionId: 's',
          channel: 'test',
          input: 'x',
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(store.persistenceError, isNotNull);
      expect(store.get('run-write-failure'), isNull);
    },
  );
}
