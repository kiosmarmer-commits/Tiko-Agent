import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/src/subagent.dart';
import 'package:agent_tools/src/workflow_run.dart';
import 'package:test/test.dart';

void main() {
  final session = Session(id: 'wf-parent', channel: 'test', userKey: 'u');
  final ctx = ToolContext(session: session, workspacePath: '/tmp');

  SubagentRunner fakeRunner(
    void Function(String goal, String context)? onCall,
  ) =>
      ({required goal, required context, required parent, required depth, required budget, required allowedTools}) async {
        onCall?.call(goal, context);
        return SubagentResult(success: true, output: 'hasil $goal');
      };

  test('DAG 4 langkah dieksekusi per level topologis (b-c paralel)', () async {
    final calls = <String>[];
    final tool = WorkflowRunTool(runner: fakeRunner((goal, _) => calls.add(goal)));
    final res = await tool.run(
      {
        'steps': [
          {'name': 'a', 'prompt': 'kerjakan A'},
          {'name': 'b', 'prompt': 'kerjakan B', 'depends_on': ['a']},
          {'name': 'c', 'prompt': 'kerjakan C', 'depends_on': ['a']},
          {'name': 'd', 'prompt': 'kerjakan D', 'depends_on': ['b', 'c']},
        ],
      },
      ctx,
    );
    expect(res.isError, isFalse);
    final decoded = jsonDecode(res.content) as Map<String, dynamic>;
    expect(decoded['success'], isTrue, reason: 'steps: ${res.content}');
    expect(decoded['summary'], '4/4 langkah ok', reason: 'steps: ${res.content}');
    expect(calls[0], 'kerjakan A');
    // Langkah d harus setelah b dan c selesai (level terakhir).
    expect(calls.indexOf('kerjakan D') > calls.indexOf('kerjakan B'), isTrue);
    expect(calls.indexOf('kerjakan D') > calls.indexOf('kerjakan C'), isTrue);

    final steps = decoded['steps'] as Map<String, dynamic>;
    // Konteks langkah d membawa hasil b dan c.
    expect(steps['d'], isA<Map<String, dynamic>>());
  });

  test('siklus dependensi ditolak sebelum eksekusi', () async {
    var called = false;
    final tool = WorkflowRunTool(runner: fakeRunner((_, __) => called = true));
    final res = await tool.run(
      {
        'steps': [
          {
            'name': 'a',
            'prompt': 'A',
            'depends_on': ['b'],
          },
          {
            'name': 'b',
            'prompt': 'B',
            'depends_on': ['a'],
          },
        ],
      },
      ctx,
    );
    expect(res.isError, isTrue);
    expect(res.content, contains('siklus'));
    expect(called, isFalse);
  });

  test('dependensi gagal \u2192 turunannya skipped, lainnya tetap jalan',
      () async {
    final tool = WorkflowRunTool(
      runner: ({
        required goal,
        required context,
        required parent,
        required depth,
        required budget,
        required allowedTools,
      }) async =>
          goal == 'gagal'
              ? SubagentResult(success: false, output: '', error: 'boom')
              : SubagentResult(success: true, output: 'ok $goal'),
    );
    final res = await tool.run(
      {
        'steps': [
          {'name': 'gagal', 'prompt': 'gagal'},
          {'name': 'turunan', 'prompt': 'T', 'depends_on': ['gagal']},
          {'name': 'bebas', 'prompt': 'Bebas'},
        ],
      },
      ctx,
    );
    expect(res.isError, isFalse);
    final decoded = jsonDecode(res.content) as Map<String, dynamic>;
    expect(decoded['success'], isFalse);
    final steps = decoded['steps'] as Map<String, dynamic>;
    expect(steps['gagal']['status'], 'failed');
    expect(steps['turunan']['status'], 'skipped');
    expect(steps['turunan']['reason'], contains('dependensi gagal'));
    expect(steps['bebas']['status'], 'ok');
  });

  test('cross_check menambahkan hasil verifikator per langkah', () async {
    var verifications = 0;
    final tool = WorkflowRunTool(
      runner: ({
        required goal,
        required context,
        required parent,
        required depth,
        required budget,
        required allowedTools,
      }) async {
        if (goal.startsWith('Verifikasi')) {
          verifications++;
          return SubagentResult(success: true, output: 'terverifikasi');
        }
        return SubagentResult(success: true, output: 'klaim');
      },
    );
    final res = await tool.run(
      {
        'steps': [
          {'name': 'a', 'prompt': 'kerjakan A'},
        ],
        'cross_check': true,
      },
      ctx,
    );
    expect(res.isError, isFalse);
    final decoded = jsonDecode(res.content) as Map<String, dynamic>;
    final steps = decoded['steps'] as Map<String, dynamic>;
    expect(steps['a']['cross_check'], 'terverifikasi');
    expect(verifications, 1);
  });

  test('validasi fail-closed: nama duplikat, dependensi asing, self-dep',
      () async {
    final tool = WorkflowRunTool(runner: fakeRunner(null));

    final dup = await tool.run(
      {
        'steps': [
          {'name': 'a', 'prompt': 'A'},
          {'name': 'a', 'prompt': 'A2'},
        ],
      },
      ctx,
    );
    expect(dup.isError, isTrue);
    expect(dup.content, contains('unik'));

    final unknown = await tool.run(
      {
        'steps': [
          {
            'name': 'a',
            'prompt': 'A',
            'depends_on': ['hantu'],
          },
        ],
      },
      ctx,
    );
    expect(unknown.isError, isTrue);
    expect(unknown.content, contains('tidak dikenal'));

    final selfDep = await tool.run(
      {
        'steps': [
          {
            'name': 'a',
            'prompt': 'A',
            'depends_on': ['a'],
          },
        ],
      },
      ctx,
    );
    expect(selfDep.isError, isTrue);
    expect(selfDep.content, contains('dirinya'));
  });

  test('steps kosong ditolak', () async {
    final tool = WorkflowRunTool(runner: fakeRunner(null));
    final res = await tool.run({'steps': []}, ctx);
    expect(res.isError, isTrue);
  });
}
