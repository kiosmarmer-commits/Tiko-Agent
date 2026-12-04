import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/ui/research_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Halaman Riset (GUI-P4): daftar run, dialog mulai riset (question +
/// concurrency), detail laporan, status error.
void main() {
  final runs = [
    const ResearchRunInfo(
      runId: 'run-1',
      question: 'Bandingkan provider AI murah',
      status: 'ok',
      summary: 'Ringkasan singkat',
      reportName: 'run-1.md',
      tokensUsed: 1200,
      toolCallCount: 8,
    ),
    const ResearchRunInfo(
      runId: 'run-2',
      question: 'Riset gagal',
      status: 'failed',
      error: 'rate limit',
    ),
  ];

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
    await tester.pump();
  }

  testWidgets('daftar run tampil + stats', (tester) async {
    await pump(
      tester,
      ResearchPage(
        runs: runs,
        online: true,
        loading: false,
        onRefresh: () async {},
      ),
    );
    expect(find.text('Bandingkan provider AI murah'), findsOneWidget);
    expect(find.text('run-1'), findsNothing);
    expect(find.textContaining('run_id run-1'), findsOneWidget);
    expect(find.textContaining('1200 token'), findsOneWidget);
    expect(find.textContaining('rate limit'), findsOneWidget);
  });

  testWidgets('empty state + loading', (tester) async {
    await pump(
      tester,
      ResearchPage(
        runs: const [],
        online: true,
        loading: false,
        onRefresh: () async {},
      ),
    );
    expect(find.textContaining('Belum ada run riset'), findsOneWidget);
    await pump(
      tester,
      ResearchPage(runs: null, online: true, loading: true),
    );
  });

  testWidgets('dialog mulai riset: question + concurrency -> onStart', (
    tester,
  ) async {
    final bodies = <Map<String, dynamic>>[];
    await pump(
      tester,
      ResearchPage(
        runs: runs,
        online: true,
        loading: false,
        onRefresh: () async {},
        onStart: (body) async => bodies.add(body),
      ),
    );
    await tester.tap(find.byKey(const Key('research-start-btn')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('research-question-field')),
      'Evaluasi model lokal terbaik',
    );
    await tester.tap(find.text('4'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('research-start-confirm')));
    await tester.pumpAndSettle();
    expect(bodies, [
      {'question': 'Evaluasi model lokal terbaik', 'max_concurrency': 4},
    ]);
  });

  testWidgets('dialog mulai riset: batal -> onStart tidak dipanggil', (
    tester,
  ) async {
    var called = false;
    await pump(
      tester,
      ResearchPage(
        runs: runs,
        online: true,
        loading: false,
        onRefresh: () async {},
        onStart: (body) async => called = true,
      ),
    );
    await tester.tap(find.byKey(const Key('research-start-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(called, isFalse);
  });

  testWidgets('detail run: report text tampil dari onShowDetail', (
    tester,
  ) async {
    await pump(
      tester,
      ResearchPage(
        runs: runs,
        online: true,
        loading: false,
        onRefresh: () async {},
        onShowDetail: (runId) async => {
          'run': {'run_id': runId},
          'report_text': 'Isi laporan lengkap untuk $runId.',
        },
      ),
    );
    await tester.tap(find.text('Bandingkan provider AI murah'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Isi laporan lengkap untuk run-1'),
        findsOneWidget);
    await tester.tap(find.text('Tutup'));
    await tester.pumpAndSettle();
  });
}
