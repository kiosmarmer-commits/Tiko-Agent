import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/ui/teams_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Halaman Tim bot (GUI-P4): daftar tim, dialog buat tim (id + anggota
/// `id: prompt` per baris), dialog jalankan tim, konfirmasi hapus.
void main() {
  final teams = [
    const TeamDoc(
      id: 'marketing',
      name: 'Tim Marketing',
      description: 'Kampanye produk',
      members: [
        TeamMemberInfo(id: 'planner', prompt: 'Buat rencana', role: 'planner'),
        TeamMemberInfo(id: 'writer', prompt: 'Tulis konten', tier: 'fast'),
      ],
    ),
  ];

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
    await tester.pump();
  }

  testWidgets('daftar tim tampil + anggota', (tester) async {
    await pump(
      tester,
      TeamsPage(
        teams: teams,
        online: true,
        loading: false,
        onRefresh: () async {},
      ),
    );
    expect(find.text('Tim Marketing'), findsOneWidget);
    expect(find.textContaining('id marketing'), findsOneWidget);
    expect(find.textContaining('2 anggota'), findsOneWidget);
    expect(find.textContaining('planner (planner)'), findsOneWidget);
  });

  testWidgets('empty state', (tester) async {
    await pump(
      tester,
      TeamsPage(
        teams: const [],
        online: true,
        loading: false,
        onRefresh: () async {},
      ),
    );
    expect(find.textContaining('Belum ada tim bot'), findsOneWidget);
  });

  testWidgets('buat tim: id + anggota diparse dari baris', (tester) async {
    final bodies = <Map<String, dynamic>>[];
    await pump(
      tester,
      TeamsPage(
        teams: teams,
        online: true,
        loading: false,
        onRefresh: () async {},
        onCreate: (body) async => bodies.add(body),
      ),
    );
    await tester.tap(find.byKey(const Key('team-create-btn')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('team-id-field')), 'qa-team');
    await tester.enterText(find.byKey(const Key('team-name-field')), 'Tim QA');
    await tester.enterText(
      find.byKey(const Key('team-members-field')),
      'tester: uji semua fitur\ncritic: tinjau hasil',
    );
    await tester.tap(find.byKey(const Key('team-save-btn')));
    await tester.pumpAndSettle();
    expect(bodies.length, 1);
    expect(bodies.first['id'], 'qa-team');
    expect(bodies.first['name'], 'Tim QA');
    final members = bodies.first['members'] as List;
    expect(members.length, 2);
    expect((members.first as Map)['id'], 'tester');
    expect((members.first as Map)['prompt'], 'uji semua fitur');
  });

  testWidgets('jalankan tim: goal + team_id -> onRun', (tester) async {
    final bodies = <Map<String, dynamic>>[];
    await pump(
      tester,
      TeamsPage(
        teams: teams,
        online: true,
        loading: false,
        onRefresh: () async {},
        onRun: (body) async => bodies.add(body),
      ),
    );
    await tester.tap(find.byKey(const Key('team-menu-marketing')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jalankan'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('team-goal-field')),
      'Rilis kampanye Q1',
    );
    await tester.tap(find.byKey(const Key('team-run-confirm')));
    await tester.pumpAndSettle();
    expect(bodies, [
      {'goal': 'Rilis kampanye Q1', 'team_id': 'marketing',
       'max_concurrency': 2},
    ]);
  });

  testWidgets('hapus tim: konfirmasi -> onDelete', (tester) async {
    final deleted = <String>[];
    await pump(
      tester,
      TeamsPage(
        teams: teams,
        online: true,
        loading: false,
        onRefresh: () async {},
        onDelete: (id) async {
          deleted.add(id);
          return true;
        },
      ),
    );
    await tester.tap(find.byKey(const Key('team-menu-marketing')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hapus').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hapus').last);
    await tester.pumpAndSettle();
    expect(deleted, ['marketing']);
  });
}
