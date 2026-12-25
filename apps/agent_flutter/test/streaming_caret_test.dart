import 'package:agent_flutter/ui/activity/streaming_caret.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) =>
    MaterialApp(home: Scaffold(body: Center(child: child)));

double _opacity(WidgetTester tester) => tester
    .widget<Opacity>(
      find.descendant(
        of: find.byKey(const ValueKey('av-caret')),
        matching: find.byType(Opacity),
      ),
    )
    .opacity;

void main() {
  testWidgets('berkedip: tampak lalu hilang dalam satu periode (AV-040)', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(const StreamingCaret(height: 16, animate: true)),
    );
    expect(find.byKey(const ValueKey('av-caret')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    expect(_opacity(tester), 1);
    await tester.pump(const Duration(milliseconds: 500));
    expect(_opacity(tester), 0);
    await tester.pump(const Duration(milliseconds: 500));
    expect(_opacity(tester), 1);
  });

  testWidgets('statis: selalu tampak dan tanpa animasi (AV-003)', (tester) async {
    await tester.pumpWidget(
      _host(const StreamingCaret(height: 16, animate: false)),
    );
    expect(find.byKey(const ValueKey('av-caret')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('av-caret')),
        matching: find.byType(Opacity),
      ),
      findsNothing,
    );
    expect(tester.hasRunningAnimations, isFalse);
  });
}
