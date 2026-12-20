import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/automation_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _snapshot = JobsSnapshot(
  jobs: [
    JobInfo(
      id: 'job-1',
      cron: '*/5 * * * *',
      prompt: 'ringkas berita',
      channel: 'http',
      userKey: 'admin',
      nextRun: '2026-11-18T13:00:00.000Z',
    ),
  ],
  deadLetters: [
    DeadLetterInfo(
      jobId: 'job-1',
      runId: 'run-1',
      text: 'output yang gagal dikirim',
      at: '2026-11-18T12:00:00.000Z',
      error: 'delivery failed',
      channel: 'http',
      prompt: 'ringkas berita',
    ),
  ],
);

Widget _wrap(AutomationPage page) => MaterialApp(home: Scaffold(body: page));

Future<void> _openDeadLetter(WidgetTester tester) async {
  final tile = find.byType(ExpansionTile).last;
  await tester.ensureVisible(tile);
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

void main() {
  final loc = lookupAppLocalizations(const Locale('id'));

  testWidgets('menampilkan state kosong dead letter queue', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const AutomationPage(
          snapshot: JobsSnapshot(),
          online: true,
          loading: false,
        ),
      ),
    );
    await tester.pump();

    expect(find.text(loc.deadLetterTitle), findsOneWidget);
    expect(find.text(loc.deadLetterEmpty), findsOneWidget);
  });

  testWidgets('replay meminta konfirmasi lalu memanggil callback dan refresh', (
    tester,
  ) async {
    final replayed = <String>[];
    var refreshes = 0;
    await tester.pumpWidget(
      _wrap(
        AutomationPage(
          snapshot: _snapshot,
          online: true,
          loading: false,
          onReplayDeadLetter: (id) async {
            replayed.add(id);
          },
          onRefresh: () async {
            refreshes++;
          },
        ),
      ),
    );
    await tester.pump();
    await _openDeadLetter(tester);

    await tester.tap(find.text(loc.deadLetterReplay));
    await tester.pumpAndSettle();
    expect(find.text(loc.deadLetterReplayTitle), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, loc.deadLetterReplay));
    await tester.pumpAndSettle();

    expect(replayed, ['job-1']);
    expect(refreshes, 1);
  });

  testWidgets('discard meminta konfirmasi sebelum menghapus entri', (
    tester,
  ) async {
    final discarded = <String>[];
    await tester.pumpWidget(
      _wrap(
        AutomationPage(
          snapshot: _snapshot,
          online: true,
          loading: false,
          onDiscardDeadLetter: (id) async {
            discarded.add(id);
          },
        ),
      ),
    );
    await tester.pump();
    await _openDeadLetter(tester);

    await tester.tap(find.text(loc.deadLetterDiscard));
    await tester.pumpAndSettle();
    expect(find.text(loc.deadLetterDiscardTitle), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, loc.deadLetterDiscard));
    await tester.pumpAndSettle();

    expect(discarded, ['job-1']);
  });
}
