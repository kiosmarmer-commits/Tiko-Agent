import 'package:agent_flutter/ui/activity/activity_glyph.dart';
import 'package:agent_flutter/ui/activity/tool_activity_kind.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) =>
    MaterialApp(home: Scaffold(body: Center(child: child)));

void main() {
  testWidgets('setiap jenis dirender tanpa exception (AC-01)', (tester) async {
    for (final kind in ToolActivityKind.values) {
      await tester.pumpWidget(_host(ActivityGlyph(kind)));
      expect(
        find.byKey(ValueKey('av-glyph-${kind.name}')),
        findsOneWidget,
        reason: kind.name,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: kind.name);
    }
  });

  testWidgets('animate: false tidak menjalankan animasi (AC-02)', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(const ActivityGlyph(ToolActivityKind.fileRead, animate: false)),
    );
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('animate: true menjalankan animasi', (tester) async {
    await tester.pumpWidget(
      _host(const ActivityGlyph(ToolActivityKind.fileRead, animate: true)),
    );
    expect(tester.hasRunningAnimations, isTrue);
  });

  testWidgets('disableAnimations menghentikan animasi (AC-02)', (tester) async {
    await tester.pumpWidget(
      _host(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: ActivityGlyph(ToolActivityKind.web),
        ),
      ),
    );
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('pergantian jenis pada widget yang sama tidak crash', (
    tester,
  ) async {
    await tester.pumpWidget(_host(const ActivityGlyph(ToolActivityKind.shell)));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpWidget(_host(const ActivityGlyph(ToolActivityKind.mcp)));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('av-glyph-mcp')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
