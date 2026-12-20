import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/ui/runs_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('durable runs, guardrails, evaluations, and replay are visible', (
    tester,
  ) async {
    var replayed = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RunsPage(
            snapshot: const RunsSnapshot(
              active: [],
              recent: [],
              truncated: false,
            ),
            online: true,
            loading: false,
            agentSnapshot: {
              'runs': [
                {
                  'id': 'run-chat-1',
                  'kind': 'chat',
                  'status': 'completed',
                  'input': 'durable task',
                  'answer': 'done',
                  'next_step': 0,
                  'traces': [
                    {'tool': 'datetime', 'verdict': 'allowed'},
                  ],
                },
              ],
              'guardrails': [
                {
                  'stage': 'tool',
                  'action': 'block',
                  'tool': 'web_fetch',
                  'rule_ids': ['PI-001'],
                },
              ],
              'evaluations': [
                {'suite': 'golden', 'score': 100, 'gate_passed': true},
              ],
            },
            onReplayAgentRun: (id) async => replayed = id,
          ),
        ),
      ),
    );

    expect(find.text('Agentic runs'), findsOneWidget);
    expect(find.text('Guardrail decisions'), findsOneWidget);
    expect(find.text('Evaluations'), findsOneWidget);
    expect(find.text('durable task'), findsOneWidget);

    await tester.tap(find.text('durable task'));
    await tester.pumpAndSettle();
    expect(find.textContaining('datetime'), findsOneWidget);
    await tester.tap(find.text('Replay'));
    expect(replayed, 'run-chat-1');
  });
}
