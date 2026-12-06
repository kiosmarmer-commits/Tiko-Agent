import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agent_flutter/ui/result_snack.dart';

void main() {
  testWidgets('showResultSnack menampilkan pesan dan aksi retry berfungsi',
      (tester) async {
    var retried = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => showResultSnack(
                  context,
                  'gagal menyimpan',
                  actionLabel: 'Coba lagi',
                  onAction: () => retried++,
                ),
                child: const Text('aksi'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('aksi'));
    await tester.pumpAndSettle();
    expect(find.text('gagal menyimpan'), findsOneWidget);
    expect(find.text('Coba lagi'), findsOneWidget);

    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();
    expect(retried, 1);
  });

  testWidgets('showResultSnack tanpa aksi merender SnackBar polos',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => showResultSnack(context, 'selesai'),
                child: const Text('aksi'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('aksi'));
    await tester.pump();
    expect(find.text('selesai'), findsOneWidget);
    expect(find.byType(SnackBarAction), findsNothing);
  });
}
