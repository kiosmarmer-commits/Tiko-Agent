import 'package:agent_flutter/ui/activity/shimmer_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) =>
    MaterialApp(home: Scaffold(body: Center(child: child)));

void main() {
  testWidgets('aktif: teks tampil dan animasi berjalan (AV-011)', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(const ShimmerText('Bekerja 3 dtk', active: true)),
    );
    expect(find.byKey(const ValueKey('av-shimmer')), findsOneWidget);
    expect(find.text('Bekerja 3 dtk'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('av-shimmer')),
        matching: find.byType(ShaderMask),
      ),
      findsOneWidget,
    );
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });

  testWidgets('tidak aktif: teks statis tanpa animasi (AV-003)', (tester) async {
    await tester.pumpWidget(
      _host(const ShimmerText('Bekerja 3 dtk', active: false)),
    );
    expect(find.text('Bekerja 3 dtk'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('av-shimmer')),
        matching: find.byType(ShaderMask),
      ),
      findsNothing,
    );
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('disableAnimations mematikan shimmer', (tester) async {
    await tester.pumpWidget(
      _host(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: ShimmerText('Bekerja 3 dtk'),
        ),
      ),
    );
    expect(tester.hasRunningAnimations, isFalse);
  });
}
