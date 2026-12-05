import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

void main() {
  testWidgets(
    'skeletonList menampilkan baris shimmer dengan Semantics memuat',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: StatusViews.skeletonList(context, rows: 4, rowHeight: 40),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(Semantics), findsWidgets);
      expect(find.byType(SkeletonListView), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('skeletonList tetap tampil saat reduce motion', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(
            builder: (context) =>
                Scaffold(body: StatusViews.skeletonList(context, rows: 2)),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(SkeletonListView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
