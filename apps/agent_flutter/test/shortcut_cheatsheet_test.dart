import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/shortcut_cheatsheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('cheat-sheet menampilkan daftar shortcut terlokalisasi',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => showShortcutCheatSheet(context),
              child: const Text('buka'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('buka'));
    await tester.pumpAndSettle();

    final loc = lookupAppLocalizations(const Locale('id'));
    expect(find.text(loc.shortcutsTitle), findsOneWidget);
    expect(find.text('Ctrl/Cmd+N'), findsOneWidget);
    expect(find.text(loc.shortcutNewChat), findsOneWidget);
    expect(find.text('Ctrl/Cmd+H'), findsOneWidget);
  });
}
