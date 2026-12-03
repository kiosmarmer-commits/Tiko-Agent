import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/ui/session_history_view.dart';

/// Pencarian isi pesan lintas sesi di halaman History: submit query →
/// section hasil muncul, tap hit membuka sesi asal; error dan hasil kosong
/// ditampilkan jujur.
void main() {
  Widget host({
    required SessionHistoryView view,
  }) =>
      MaterialApp(home: Scaffold(body: view));

  SessionHistoryView buildView({
    required void Function(String id) onSelect,
    Future<List<Map<String, dynamic>>> Function(String, {required int limit})?
        onSearchMessages,
  }) =>
      SessionHistoryView(
        sessions: [
          const SessionSummary(
            id: 's1',
            channel: 'http',
            title: 'Riset Q1',
            updatedAt: '2026-12-01T08:00:00Z',
            turns: 2,
          ),
        ],
        current: '',
        online: true,
        loading: false,
        onRefresh: () async {},
        onSelect: onSelect,
        onRename: (_, __) async {},
        onDelete: (_) async {},
        onSearchMessages: onSearchMessages,
      );

  testWidgets('submit query menampilkan section hasil, tap membuka sesi', (
    tester,
  ) async {
    String? opened;
    await tester.pumpWidget(
      host(
        view: buildView(
          onSelect: (id) => opened = id,
          onSearchMessages: (query, {required int limit}) async {
            expect(query, 'penjualan');
            expect(limit, 20);
            return [
              {
                'session_id': 's1',
                'role': 'user',
                'snippet': '…analisa data penjualan…',
                'score': 2.5,
                'title': 'Riset Q1',
              },
            ];
          },
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).first, 'penjualan');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('history-message-results')), findsOneWidget);
    expect(find.byKey(const Key('msg-hit-0')), findsOneWidget);
    expect(find.text('Riset Q1'), findsWidgets);

    await tester.tap(find.byKey(const Key('msg-hit-0')));
    await tester.pump();
    expect(opened, 's1');
  });

  testWidgets('hasil kosong menampilkan pesan tidak ada cocok', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        view: buildView(
          onSelect: (_) {},
          onSearchMessages: (query, {required int limit}) async => [],
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'xyz');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Tidak ada isi pesan yang cocok.'), findsOneWidget);
  });

  bool hasMarkedSpan(InlineSpan span) {
    if (span is! TextSpan) return false;
    if (span.style?.backgroundColor != null) return true;
    return span.children?.any(hasMarkedSpan) ?? false;
  }

  testWidgets('istilah query di-highlight di judul dan snippet', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        view: buildView(
          onSelect: (_) {},
          onSearchMessages: (query, {required int limit}) async => [
            {
              'session_id': 's1',
              'role': 'user',
              'snippet': 'analisa data penjualan bulanan',
              'score': 2.5,
              'title': 'Riset penjualan',
            },
          ],
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'penjualan');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    final tiles = tester.widgetList<ListTile>(
      find.byKey(const Key('msg-hit-0')),
    );
    expect(tiles, hasLength(1));
    final markedTitle = hasMarkedSpan(
      (tiles.first.title as Text).textSpan!,
    );
    final markedSnippet = hasMarkedSpan(
      (tiles.first.subtitle as Text).textSpan!,
    );
    expect(markedTitle, isTrue);
    expect(markedSnippet, isTrue);
  });

  testWidgets('error handler ditampilkan, aplikasi tetap hidup', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        view: buildView(
          onSelect: (_) {},
          onSearchMessages: (query, {required int limit}) async {
            throw StateError('daemon down');
          },
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'abc');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.textContaining('Pencarian isi pesan gagal'), findsOneWidget);
  });
}
