import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agent_flutter/main.dart';
import 'package:agent_flutter/ui/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
      expect(find.byKey(const Key('btn-retry-msg-1')), findsOneWidget);
      expect(find.byKey(const Key('btn-copy-msg-1')), findsOneWidget);
      expect(find.byKey(const Key('btn-chat-regenerate')), findsNothing);
      // Feedback tetap muncul untuk turn terakhir (meski gagal) — atribusi
      // hanya boleh satu pasang.
      expect(find.byKey(const Key('btn-feedback-up-1')), findsOneWidget);
      expect(find.byKey(const Key('btn-feedback-down-1')), findsOneWidget);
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

  testWidgets(
    'edit pesan user terakhir mengganti turn secara utuh (branch-on-edit)',
    (tester) async {
      await pumpApp(tester);

      await tester.enterText(find.byType(TextField).last, 'pesan awal');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }

      await tester.tap(find.byKey(const Key('btn-edit-msg-0')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byType(TextField).last, 'prompt diedit');
      await tester.tap(find.text('Kirim ulang'));
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }

      expect(find.text('pesan awal'), findsNothing);
      expect(find.text('prompt diedit'), findsOneWidget);
    },
  );

  testWidgets(
    'tombol ekspor di header chat fail-soft saat daemon offline',
    (tester) async {
      await pumpApp(tester);

      await tester.tap(find.byKey(const Key('btn-chat-export')));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.textContaining('Gagal mengekspor'), findsOneWidget);
    },
  );

  testWidgets(
    'draft composer tersimpan ke storage dan dimuat ulang saat restart',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await pumpApp(tester);

      await tester.enterText(find.byType(TextField).last, 'draft tersimpan');
      await tester.pump(const Duration(milliseconds: 100));

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('chat.drafts'), contains('draft tersimpan'));

      // "Restart": app baru (key berbeda → tree dibangun ulang) membaca
      // draft dari storage yang sama.
      await tester.pumpWidget(
        AgentApp(
          key: UniqueKey(),
          initialBaseUrl: 'http://localhost:8787',
          initialToken: 'test-token',
          initialSettings: AppSettings(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('draft tersimpan'), findsOneWidget);
    },
  );

  testWidgets(
    'locale default id: empty state offline berbahasa Indonesia',
    (tester) async {
      await pumpApp(tester);

      expect(find.text('Daemon tidak terjangkau'), findsOneWidget);
    },
  );

  testWidgets(
    'locale en: empty state offline berbahasa Inggris',
    (tester) async {
      final app = AgentApp(
        initialBaseUrl: 'http://localhost:8787',
        initialToken: 'test-token',
        initialSettings: AppSettings(language: 'en'),
      );
      await tester.pumpWidget(app);
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Daemon unreachable'), findsOneWidget);
      expect(find.text('Daemon tidak terjangkau'), findsNothing);
      expect(find.text('Check connection'), findsOneWidget);
    },
  );
}
