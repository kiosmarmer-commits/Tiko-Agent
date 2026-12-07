import 'package:agent_flutter/ui/pages/chat_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Dialog bantuan slash command (GUI-P4, paritas `/help` TUI): daftar
/// perintah runtime tampil lengkap dan bisa ditutup.
void main() {
  testWidgets('slash help: semua perintah runtime tampil', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: Builder(builder: (context) {
        return Center(
          child: FilledButton(
            key: const Key('open-help'),
            onPressed: () => showSlashCommandHelp(context),
            child: const Text('open'),
          ),
        );
      }))),
    );

    await tester.tap(find.byKey(const Key('open-help')));
    await tester.pumpAndSettle();

    expect(find.text('Perintah slash'), findsOneWidget);
    expect(find.textContaining('/btw', findRichText: true), findsOneWidget);
    expect(find.textContaining('/compact', findRichText: true), findsOneWidget);
    expect(
        find.textContaining('/plan <tugas>', findRichText: true),
        findsOneWidget);
    expect(
        find.textContaining('/plan-execute', findRichText: true),
        findsOneWidget);
    expect(find.textContaining('/insights', findRichText: true), findsOneWidget);
    expect(find.textContaining('/pause', findRichText: true), findsOneWidget);
    expect(find.textContaining('/resume', findRichText: true), findsOneWidget);
    expect(find.textContaining('/fast', findRichText: true), findsOneWidget);
    expect(find.textContaining('/reasoning', findRichText: true), findsOneWidget);
    expect(find.textContaining('/feedback', findRichText: true), findsOneWidget);

    await tester.tap(find.text('Tutup'));
    await tester.pumpAndSettle();
    expect(find.text('Perintah slash'), findsNothing);
  });
}
