import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agent_flutter/main.dart';
import 'package:agent_flutter/ui/settings_store.dart';

/// Chat-UX P1 lanjutan: interaksi pencarian di halaman chat — filter pesan,
/// highlight istilah pada bubble user, dan Esc menutup bar pencarian.
void main() {
  Future<AgentApp> pumpApp(WidgetTester tester) async {
    final app = AgentApp(
      initialBaseUrl: 'http://localhost:8787',
      initialToken: 'test-token',
      initialSettings: AppSettings(),
    );
    await tester.pumpWidget(app);
    await tester.pump(const Duration(milliseconds: 100));
    return app;
  }

  Future<void> seedErrorTurn(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField).last, 'buat file x');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets(
    'search aktif memfilter pesan dan menutup dengan Esc (list kembali penuh)',
    (tester) async {
      await pumpApp(tester);
      await seedErrorTurn(tester);

      await tester.tap(find.byKey(const Key('btn-chat-search')));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.enterText(
        find.byKey(const Key('chat-search-field')),
        'file',
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('chat-search-bar')), findsOneWidget);
      expect(find.text('1 cocok'), findsOneWidget);
      expect(find.textContaining('buat file x'), findsOneWidget);
      expect(find.byKey(const Key('btn-copy-msg-1')), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('chat-search-bar')), findsNothing);
      expect(find.byKey(const Key('btn-copy-msg-1')), findsOneWidget);
    },
  );
}
