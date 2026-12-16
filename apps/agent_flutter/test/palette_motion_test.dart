import 'package:agent_flutter/ui/command_palette.dart';
import 'package:agent_flutter/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('UI-UX docs/108: micro-interaction & aksesibilitas gerak', () {
    testWidgets('palette terbuka dengan animasi dan bisa dipakai',
        (tester) async {
      var selected = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => showCommandPalette(context, [
                  PaletteAction('Buka dashboard', () => selected = true),
                ]),
                child: const Text('buka'),
              ),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('buka'));
      // Di tengah transisi masuk: konten sudah ada di tree (fade in).
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('Buka dashboard'), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buka dashboard'));
      await tester.pumpAndSettle();
      expect(selected, isTrue);
    });

    testWidgets('palette reduce motion: konten langsung tampil penuh',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () => showCommandPalette(context, [
                    PaletteAction('Aksi instan', () {}),
                  ]),
                  child: const Text('buka'),
                ),
              ),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('buka'));
      await tester.pump();
      expect(find.text('Aksi instan'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    test('tikoSplashFor: reduce motion → NoSplash, normal → InkSparkle', () {
      expect(tikoSplashFor(true), NoSplash.splashFactory);
      expect(tikoSplashFor(false), InkSparkle.splashFactory);
    });
  });
}
