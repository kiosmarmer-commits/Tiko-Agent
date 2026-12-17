import 'package:agent_flutter/ui/mission_board_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Papan misi (F21): panel autopilot (status + jeda/lanjut), kebijakan
/// retensi (entri + reset), daftar kartu misi dengan chip state, tombol
/// Kerjakan hanya untuk backlog/failed, scan button, dan empty states.

Map<String, dynamic> _card(
  String id, {
  String title = 'Misi: perbaiki build',
  String state = 'backlog',
  String result = '',
}) =>
    {
      'id': id,
      'title': title,
      'state': state,
      'result': result,
      'updated_at': '2026-01-01T00:00:00Z',
    };

Widget host(MissionBoardView view) =>
    MaterialApp(home: Scaffold(body: view));

void main() {
  testWidgets('belum dimuat: empty state jujur, tanpa spinner permanen',
      (tester) async {
    await tester.pumpWidget(host(MissionBoardView(
      online: true,
      cards: null,
      onRefresh: null,
      autoRefresh: false,
    )));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('Belum ada snapshot'), findsOneWidget);
  });

  testWidgets('kartu kosong setelah dimuat: ajakan scan/autopilot',
      (tester) async {
    await tester.pumpWidget(host(MissionBoardView(
      online: true,
      cards: const [],
      autopilot: {'enabled': false},
      retention: {'entries': <Map<String, dynamic>>[]},
      autoRefresh: false,
    )));
    expect(find.textContaining('Belum ada kartu misi'), findsOneWidget);
    expect(find.textContaining('Autopilot nonaktif'), findsOneWidget);
    expect(find.textContaining('Autopilot: nonaktif'), findsOneWidget);
  });

  testWidgets('render autopilot aktif: counter jujur + tombol Jeda',
      (tester) async {
    var paused = false;
    await tester.pumpWidget(host(MissionBoardView(
      online: true,
      cards: const [],
      autopilot: {
        'enabled': true,
        'paused': false,
        'ticks': 5,
        'executed': 3,
        'failed': 1,
        'scans': 4,
        'proposed': 2,
        'skipped': 0,
      },
      retention: {'entries': <Map<String, dynamic>>[]},
      onPauseResume: (p) async {
        paused = p;
        return true;
      },
      autoRefresh: false,
    )));
    expect(find.textContaining('tick 5'), findsOneWidget);
    await tester.tap(find.text('Jeda'));
    await tester.pump();
    expect(paused, isTrue);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('daftar kartu: judul tanpa prefix Misi:, chip state, '
      'Kerjakan hanya untuk backlog/failed', (tester) async {
    await tester.pumpWidget(host(MissionBoardView(
      online: true,
      cards: [
        _card('c1', state: 'backlog'),
        _card('c2', title: 'Misi: riset provider', state: 'done',
            result: 'selesai dengan verifikasi'),
        _card('c3',
            title: 'Misi: pulihkan build',
            state: 'failed',
            result: 'compile error'),
        _card('c4', title: 'Task biasa bukan misi', state: 'doing'),
      ],
      autopilot: {'enabled': true},
      retention: {'entries': <Map<String, dynamic>>[]},
      onExecute: (_) async => true,
      autoRefresh: false,
    )));
    expect(find.text('perbaiki build'), findsOneWidget);
    expect(find.text('riset provider'), findsOneWidget);
    expect(find.text('selesai dengan verifikasi'), findsOneWidget);
    expect(find.text('backlog'), findsOneWidget);
    expect(find.text('failed'), findsOneWidget);
    expect(find.text('done'), findsOneWidget);
    final kerjakan = find.text('Kerjakan');
    expect(kerjakan, findsNWidgets(2));
  });

  testWidgets('retensi: entri + flag tereskalasi + reset satu entri',
      (tester) async {
    String? resetKey;
    await tester.pumpWidget(host(MissionBoardView(
      online: true,
      cards: const [],
      autopilot: {'enabled': true},
      retention: {
        'enabled': true,
        'max_followups_per_source': 3,
        'entries': [
          {
            'key': 'kanban_failed|c1',
            'added': 3,
            'last_add_ms': 1,
            'notified': true,
          },
        ],
      },
      onRetentionReset: (key) async {
        resetKey = key;
        return true;
      },
      autoRefresh: false,
    )));
    expect(find.textContaining('kanban_failed|c1'), findsOneWidget);
    expect(find.textContaining('tereskalasi'), findsOneWidget);
    await tester.tap(find.byTooltip('Reset entri ini'));
    await tester.pump();
    expect(resetKey, 'kanban_failed|c1');
  });

  testWidgets('error banner tampil dengan retry', (tester) async {
    var refreshed = 0;
    await tester.pumpWidget(host(MissionBoardView(
      online: true,
      cards: null,
      error: 'koneksi gagal',
      onRefresh: () async => refreshed++,
      autoRefresh: false,
    )));
    expect(find.textContaining('koneksi gagal'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.refresh_outlined));
    await tester.pump();
    expect(refreshed, 1);
  });
}
