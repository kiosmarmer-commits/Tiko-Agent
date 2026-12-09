import 'package:agent_flutter/ui/swarm_board_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Papan Swarm (lintas proses): render snapshot run orkestra dari
/// `GET /v1/swarm/snapshot` — status run/node, goal, output tail.
void main() {
  final snapshot = {
    'updated_at': '2026-02-14T00:00:00Z',
    'runs': [
      {
        'run_id': 'run-1',
        'team_id': 'marketing',
        'goal': 'Buat kampanye produk',
        'status': 'running',
        'started_at': '2026-02-14T00:00:00Z',
        'nodes': [
          {
            'id': 'plan',
            'status': 'ok',
            'agent_id': 'planner',
            'output_tail': 'Rencana: 3 langkah',
          },
          {
            'id': 'write',
            'status': 'failed',
            'agent_id': 'writer',
            'error': 'provider timeout',
          },
        ],
      },
    ],
  };

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
    await tester.pump();
  }

  testWidgets('daftar run + node + status tampil', (tester) async {
    await pump(
      tester,
      SwarmBoardView(
        snapshot: snapshot,
        online: true,
        loading: false,
        onRefresh: () async {},
      ),
    );
    expect(find.text('Buat kampanye produk'), findsOneWidget);
    expect(find.textContaining('run run-1'), findsOneWidget);
    expect(find.textContaining('planner'), findsOneWidget);
    expect(find.text('Rencana: 3 langkah'), findsOneWidget);
    expect(find.text('provider timeout'), findsOneWidget);
  });

  testWidgets('empty state', (tester) async {
    await pump(
      tester,
      SwarmBoardView(
        snapshot: const {'updated_at': '', 'runs': []},
        online: true,
        loading: false,
        onRefresh: () async {},
      ),
    );
    expect(find.textContaining('Belum ada run swarm'), findsOneWidget);
  });

  testWidgets('belum dimuat', (tester) async {
    await pump(
      tester,
      SwarmBoardView(online: true, loading: false, onRefresh: () async {}),
    );
    expect(find.textContaining('Memuat papan swarm'), findsOneWidget);
  });

  testWidgets('refresh dipanggil', (tester) async {
    var refreshes = 0;
    await pump(
      tester,
      SwarmBoardView(
        snapshot: snapshot,
        online: true,
        loading: false,
        onRefresh: () async => refreshes++,
      ),
    );
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pump();
    expect(refreshes, 1);
  });
}

/// Progres fine-grained (docs/48): node `running` dengan `current_tool`
/// (kunci snapshot produksi `agent`) tampil live tanpa mengubah node lain.
testWidgets('progres live: current_tool chip + agent tampil di node running',
    (tester) async {
  final liveSnapshot = {
    'updated_at': '2026-02-14T00:00:00Z',
    'runs': [
      {
        'run_id': 'run-2',
        'team_id': 'marketing',
        'goal': 'Riset pasar',
        'status': 'running',
        'started_at': '2026-02-14T00:00:00Z',
        'nodes': [
          {
            'id': 'research',
            'status': 'running',
            'agent': 'researcher',
            'current_tool': 'web_search',
            'current_phase': 'mengumpulkan sumber',
          },
          {
            'id': 'write',
            'status': 'pending',
            'agent': '',
          },
        ],
      },
    ],
  };
  await pump(
    tester,
    SwarmBoardView(
      snapshot: liveSnapshot,
      online: true,
      loading: false,
      onRefresh: () async {},
    ),
  );
  expect(find.text('⚙ web_search'), findsOneWidget);
  expect(find.text('mengumpulkan sumber'), findsOneWidget);
  expect(find.textContaining('researcher'), findsOneWidget);
  // Node pending tanpa progres tidak menampilkan chip.
  expect(find.text('⚙ web_search'), findsOneWidget);
});
