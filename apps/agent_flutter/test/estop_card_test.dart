import 'package:agent_flutter/ui/estop_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agent_flutter/data/models.dart';

/// Kartu ESTOP (GUI-P4): status engaged/released, dialog engage (reason) +
/// dialog release konfirmasi, callback onToggle dipanggil dengan argumen
/// benar, snackbar hasil.
void main() {
  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))),
    );
    await tester.pump();
  }

  testWidgets('status released: label + tombol engage', (tester) async {
    await pump(
      tester,
      EstopCard(snapshot: const EstopSnapshot(engaged: false)),
    );
    expect(find.text('Runtime berjalan normal'), findsOneWidget);
    expect(find.text('Aktifkan ESTOP'), findsOneWidget);
  });

  testWidgets('status engaged: label + alasan tampil', (tester) async {
    await pump(
      tester,
      EstopCard(
        snapshot: const EstopSnapshot(
          engaged: true,
          reason: 'deploy besar',
          engagedAt: '2026-02-10T15:30:00Z',
        ),
      ),
    );
    expect(find.text('ESTOP AKTIF — turn baru dijeda'), findsOneWidget);
    expect(find.textContaining('deploy besar'), findsOneWidget);
    expect(find.text('Lepaskan ESTOP'), findsOneWidget);
  });

  testWidgets('engage: dialog reason -> onToggle(true, reason)', (
    tester,
  ) async {
    String? engagedReason;
    bool? engagedValue;
    await pump(
      tester,
      EstopCard(
        snapshot: const EstopSnapshot(engaged: false),
        onToggle: (engaged, reason) async {
          engagedValue = engaged;
          engagedReason = reason;
          return true;
        },
      ),
    );
    await tester.tap(find.byKey(const Key('estop-engage-btn')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('estop-reason-field')),
        'maintenansi');
    await tester.tap(find.byKey(const Key('estop-engage-confirm')));
    await tester.pumpAndSettle();
    expect(engagedValue, isTrue);
    expect(engagedReason, 'maintenansi');
  });

  testWidgets('engage: batal -> onToggle tidak dipanggil', (tester) async {
    var called = false;
    await pump(
      tester,
      EstopCard(
        snapshot: const EstopSnapshot(engaged: false),
        onToggle: (_, __) async {
          called = true;
          return true;
        },
      ),
    );
    await tester.tap(find.byKey(const Key('estop-engage-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(called, isFalse);
  });

  testWidgets('release: konfirmasi -> onToggle(false, null)', (tester) async {
    bool? engagedValue;
    await pump(
      tester,
      EstopCard(
        snapshot: const EstopSnapshot(engaged: true, reason: 'deploy'),
        onToggle: (engaged, reason) async {
          engagedValue = engaged;
          return true;
        },
      ),
    );
    await tester.tap(find.byKey(const Key('estop-release-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('estop-release-confirm')));
    await tester.pumpAndSettle();
    expect(engagedValue, isFalse);
  });

  testWidgets('release: batal -> onToggle tidak dipanggil', (tester) async {
    var called = false;
    await pump(
      tester,
      EstopCard(
        snapshot: const EstopSnapshot(engaged: true),
        onToggle: (_, __) async {
          called = true;
          return true;
        },
      ),
    );
    await tester.tap(find.byKey(const Key('estop-release-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(called, isFalse);
  });
}
