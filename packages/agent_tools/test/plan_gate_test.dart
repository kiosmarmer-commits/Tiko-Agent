import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/src/plan_gate.dart';
import 'package:test/test.dart';

void main() {
  late Directory temp;
  late PlanGateStore store;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('tiko-plan-gate-test');
    store = PlanGateStore(dir: temp.path);
  });

  tearDown(() {
    temp.deleteSync(recursive: true);
  });

  ToolContext ctx(String sessionId) => ToolContext(
        session: Session(id: sessionId, channel: 'test', userKey: 'u'),
        workspacePath: temp.path,
      );

  test('submit \u2192 execute ditolak saat masih awaiting_approval (fail-closed)',
      () async {
    final record = store.submit(
      sessionId: 's-1',
      title: 'Refactor modul auth',
      steps: ['Audit dependensi', 'Tulis test', 'Refactor bertahap'],
    );
    expect(record.status, PlanStatus.awaitingApproval);
    expect(record.steps, hasLength(3));

    // Agent TIDAK bisa memulai eksekusi sebelum user menyetujui.
    expect(
      () => store.beginExecution(id: record.id, sessionId: 's-1'),
      throwsStateError,
    );

    final viaTool = await PlanExecuteTool(store).run(
      {'plan_id': record.id},
      ctx('s-1'),
    );
    expect(viaTool.isError, isTrue);
  });

  test('approve \u2192 beginExecution ok \u2192 markDone', () {
    final record = store.submit(
      sessionId: 's-1',
      title: 'Rencana A',
      steps: ['langkah 1'],
    );

    final decided = store.decide(record.id, approve: true, actor: 'user-1');
    expect(decided!.status, PlanStatus.approved);
    expect(decided.decidedBy, 'user-1');

    final started = store.beginExecution(id: record.id, sessionId: 's-1');
    expect(started.status, PlanStatus.executing);

    final done = store.markDone(record.id, sessionId: 's-1');
    expect(done!.status, PlanStatus.done);
  });

  test('reject path: beginExecution tetap ditolak setelah user menolak', () {
    final record = store.submit(
      sessionId: 's-1',
      title: 'Rencana B',
      steps: ['langkah 1'],
    );
    final decided = store.decide(
      record.id,
      approve: false,
      reason: 'terlalu berisiko',
    );
    expect(decided!.status, PlanStatus.rejected);
    expect(decided.decisionReason, 'terlalu berisiko');
    expect(
      () => store.beginExecution(id: record.id, sessionId: 's-1'),
      throwsStateError,
    );
  });

  test('rencana sesi lain tidak bisa dieksekusi (validasi session_id)', () {
    final record = store.submit(
      sessionId: 's-1',
      title: 'Rencana C',
      steps: ['langkah 1'],
    );
    store.decide(record.id, approve: true);
    expect(
      () => store.beginExecution(id: record.id, sessionId: 's-2'),
      throwsStateError,
    );
  });

  test('list memfilter per sesi dan persist antar instance', () {
    final a = store.submit(sessionId: 's-1', title: 'P1', steps: ['x']);
    store.submit(sessionId: 's-2', title: 'P2', steps: ['y']);

    final onlyS1 = store.list(sessionId: 's-1');
    expect(onlyS1, hasLength(1));
    expect(onlyS1.single.id, a.id);

    // Persist: instance baru dari disk yang sama tetap melihat rencana.
    final other = PlanGateStore(dir: temp.path);
    expect(other.get(a.id)!.title, 'P1');
  });

  test('onEvent terpicu untuk siklus penuh rencana', () {
    final events = <String>[];
    final bus = PlanGateStore(
      dir: temp.path,
      onEvent: (type, data) => events.add(type),
    );
    final record = bus.submit(sessionId: 's-1', title: 'P', steps: ['x']);
    bus.decide(record.id, approve: true);
    bus.beginExecution(id: record.id, sessionId: 's-1');
    bus.markDone(record.id, sessionId: 's-1');
    expect(events, [
      'plan.submitted',
      'plan.approved',
      'plan.execution_started',
      'plan.done',
    ]);
  });

  test('tool plan_submit membuat rencana ber-status awaiting_approval', () async {
    final res = await PlanSubmitTool(store).run(
      {
        'title': 'Rencana tool',
        'steps': ['langkah 1', 'langkah 2'],
      },
      ctx('s-9'),
    );
    expect(res.isError, isFalse);
    final decoded = jsonDecode(res.content) as Map<String, dynamic>;
    expect(decoded['success'], isTrue);
    expect(decoded['status'], PlanStatus.awaitingApproval.name);

    final listed = store.list(sessionId: 's-9');
    expect(listed, hasLength(1));
  });

  test('plan_status: rencana sesi lain tidak terlihat', () async {
    final record = store.submit(sessionId: 's-1', title: 'P', steps: ['x']);
    final foreign = await PlanStatusTool(store).run(
      {'plan_id': record.id},
      ctx('s-2'),
    );
    expect(foreign.isError, isTrue);

    final own = await PlanStatusTool(store).run(
      {'plan_id': record.id},
      ctx('s-1'),
    );
    expect(own.isError, isFalse);
    final decoded = jsonDecode(own.content) as Map<String, dynamic>;
    expect(decoded['status'], PlanStatus.awaitingApproval.name);
  });

  test('submit divalidasi: judul kosong dan langkah kosong ditolak', () {
    expect(
      () => store.submit(sessionId: 's-1', title: '  ', steps: ['x']),
      throwsArgumentError,
    );
    expect(
      () => store.submit(sessionId: 's-1', title: 'P', steps: []),
      throwsArgumentError,
    );
  });
}
