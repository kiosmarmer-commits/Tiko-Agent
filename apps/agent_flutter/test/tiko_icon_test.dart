import 'package:agent_flutter/app/app_routes.dart';
import 'package:agent_flutter/ui/icons/tiko_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Finder _paintOf(Finder icon) =>
    find.descendant(of: icon, matching: find.byType(CustomPaint));

void main() {
  testWidgets('every internal glyph paints without exceptions', (tester) async {
    for (final glyph in TikoGlyph.values) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(child: TikoIcon(glyph, semanticLabel: glyph.name)),
          ),
        ),
      );
      expect(find.byType(TikoIcon), findsOneWidget, reason: glyph.name);
      expect(_paintOf(find.byType(TikoIcon)), findsOneWidget, reason: glyph.name);
      expect(tester.takeException(), isNull, reason: glyph.name);
    }
  });

  testWidgets('every application route references an internal glyph', (
    tester,
  ) async {
    for (final route in kAppRoutes) {
      expect(TikoGlyph.values, contains(route.icon), reason: route.route.name);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: TikoIcon(route.icon, semanticLabel: route.label),
            ),
          ),
        ),
      );
      expect(find.byType(TikoIcon), findsOneWidget, reason: route.route.name);
      expect(tester.takeException(), isNull, reason: route.route.name);
    }
  });

  testWidgets('custom icon exposes its supplied semantic label', (tester) async {
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TikoIcon(TikoGlyph.warning, semanticLabel: 'Warning'),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Warning'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('icon takes size from IconTheme and explicit size wins', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: IconTheme(
            data: IconThemeData(size: 30, color: Color(0xFF123456)),
            child: Column(
              children: [
                TikoIcon(TikoGlyph.home, key: Key('themed')),
                TikoIcon(TikoGlyph.home, key: Key('explicit'), size: 19),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byKey(const Key('themed'))), const Size(30, 30));
    expect(tester.getSize(find.byKey(const Key('explicit'))), const Size(19, 19));
    expect(tester.takeException(), isNull);
  });
}
