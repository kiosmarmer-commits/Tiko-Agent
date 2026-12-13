import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/pages/shell_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Plan gate UI (docs/61): seksi rencana di halaman Approvals.
///
/// Golden-safe: seksi plans tidak dirender bila `plans` kosong atau
/// `onDecidePlan == null` (daemon lama), sehingga tampilan lama identik.
void main() {
  Future<void> pumpApprovals(
    WidgetTester tester, {
    List<Map<String, dynamic>> plans = const [],
    Future<void> Function(String id, bool approve)? onDecidePlan,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: ApprovalsPage(
            approvals: const [],
            plans: plans,
            online: true,
            loading: false,
            onRefresh: () async {},
            onDecide: (_, _) async {},
            onDecidePlan: onDecidePlan,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Map<String, dynamic> plan(
    String id, {
    String status = 'awaiting_approval',
  }) =>
      {
        'id': id,
        'session_id': 'sess-1',
        'title': 'Rencana deploy $id',
        'steps': ['langkah a', 'langkah b'],
        'status': status,
        'created_at': '2026-12-13T00:00:00Z',
      };

  testWidgets('seksi plans dirender: kartu waiting + tombol keputusan',
      (tester) async {
    final decisions = <String>[];
    await pumpApprovals(
      tester,
      plans: [
        plan('p1'),
        plan('p2', status: 'approved'),
        plan('p3', status: 'rejected'),
      ],
      onDecidePlan: (id, approve) async =>
          decisions.add('$id:${approve ? 'ok' : 'no'}'),
    );

    expect(find.byKey(const Key('plan-card-p1')), findsOneWidget);
    expect(find.text('Rencana deploy p1'), findsOneWidget);
    // Riwayat keputusan (decided) tampil sebagai ListTile dense.
    expect(find.text('approved · Rencana deploy p2'), findsOneWidget);
    expect(find.text('rejected · Rencana deploy p3'), findsOneWidget);

    await tester.tap(find.byKey(const Key('plan-approve-p1')));
    await tester.pump();
    expect(decisions, ['p1:ok']);

    await tester.tap(find.byKey(const Key('plan-reject-p1')));
    await tester.pump();
    expect(decisions, ['p1:ok', 'p1:no']);
  });

  testWidgets('plans kosong: seksi tidak dirender (golden-safe)',
      (tester) async {
    await pumpApprovals(
      tester,
      plans: const [],
      onDecidePlan: (_, _) async {},
    );
    expect(find.byType(Card), findsNothing);
    expect(find.text('Rencana menunggu persetujuan'), findsNothing);
  });

  testWidgets('onDecidePlan null (daemon lama): seksi tidak dirender',
      (tester) async {
    await pumpApprovals(tester, plans: [plan('p1')]);
    expect(find.byKey(const Key('plan-card-p1')), findsNothing);
  });

  testWidgets('waiting kosong tapi ada riwayat: teks kosong jujur',
      (tester) async {
    await pumpApprovals(
      tester,
      plans: [plan('p1', status: 'approved')],
      onDecidePlan: (_, _) async {},
    );
    expect(find.byKey(const Key('plan-card-p1')), findsNothing);
    expect(find.text('Tidak ada rencana yang menunggu persetujuan.'),
        findsOneWidget);
    expect(find.text('approved · Rencana deploy p1'), findsOneWidget);
  });
}
