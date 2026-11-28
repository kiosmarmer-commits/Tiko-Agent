import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agent_flutter/main.dart';
import 'package:agent_flutter/ui/settings_store.dart';

void main() {
  // Harness AgentApp memakai AgentApiClient nyata yang gagal terhubung di
  // test (tidak ada daemon) — memodelkan kondisi offline & error turn.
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

  testWidgets(
    'empty state chat saat offline menampilkan state daemon tidak terjangkau, bukan starter prompt',
    (tester) async {
      await pumpApp(tester);

      expect(find.text('Daemon tidak terjangkau'), findsOneWidget);
      expect(find.byKey(const Key('btn-check-online')), findsOneWidget);
      expect(find.text('Mulai percakapan dengan Tiko'), findsNothing);
      expect(find.text('Ringkas workspace saya'), findsNothing);
    },
  );

  testWidgets(
    'bubble error turn: Coba lagi tersedia, Regenerate tidak, Salin tersedia',
    (tester) async {
      await pumpApp(tester);

      await tester.enterText(find.byType(TextField).last, 'buat file x');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }

      expect(find.textContaining('Gagal:'), findsWidgets);
      expect(find.text('Coba lagi'), findsOneWidget);
      expect(find.text('Salin'), findsOneWidget);
      expect(find.byKey(const Key('btn-chat-regenerate')), findsNothing);
      // Feedback tetap muncul untuk turn terakhir (meski gagal) — atribusi
      // hanya boleh satu pasang.
      expect(find.text('Bagus'), findsOneWidget);
      expect(find.text('Kurang'), findsOneWidget);
    },
  );

  testWidgets(
    'timestamp pesan tampil subtle di bawah bubble',
    (tester) async {
      await pumpApp(tester);

      await tester.enterText(find.byType(TextField).last, 'halo mouse');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }

      expect(
        find.textContaining(RegExp(r'^\d{2}:\d{2}$')),
        findsAtLeastNWidgets(2),
      );
    },
  );
}
