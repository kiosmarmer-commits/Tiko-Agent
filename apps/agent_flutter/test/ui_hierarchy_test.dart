import 'package:agent_flutter/app/app_routes.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/shell/desktop_shell.dart';
import 'package:agent_flutter/ui/events_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrapL10n(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('id'),
      home: Scaffold(body: child),
    );

void main() {
  group('UI-UX docs/114: hierarchy, rail collapse, empty state', () {
    testWidgets('rail desktop collapsed: ikon saja + tombol bentangkan',
        (tester) async {
      var toggled = false;
      var selected = AppRoute.chat;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => _wrapL10n(DesktopShell(
            selected: selected,
            onSelect: (r) => setState(() => selected = r),
            collapsed: true,
            onToggleRail: () => setState(() => toggled = true),
            child: const SizedBox.shrink(),
          )),
        ),
      );
      await tester.pump();

      // Mode ciutkan: pencarian percakapan disembunyikan (butuh lebar),
      // ikon destinasi tetap ada dan bisa dipilih.
      expect(find.byKey(const Key('rail-search')), findsNothing);
      expect(find.byKey(const Key('btn-rail-expand')), findsOneWidget);
      expect(find.byKey(const Key('btn-rail-collapse')), findsNothing);

      await tester.tap(find.byKey(const Key('btn-rail-expand')));
      await tester.pump();
      expect(toggled, isTrue);
    });

    testWidgets('rail desktop expanded: tombol ciutkan tersedia',
        (tester) async {
      var toggled = false;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => _wrapL10n(DesktopShell(
            selected: AppRoute.chat,
            onSelect: (_) {},
            collapsed: false,
            onToggleRail: () => setState(() => toggled = true),
            child: const SizedBox.shrink(),
          )),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('btn-rail-collapse')), findsOneWidget);
      expect(find.byKey(const Key('rail-search')), findsNothing);
      await tester.tap(find.byKey(const Key('btn-rail-collapse')));
      await tester.pump();
      expect(toggled, isTrue);
    });

    testWidgets('Events empty: hint + CTA buka Chat terpanggil',
        (tester) async {
      var chatOpened = false;
      await tester.pumpWidget(_wrapL10n(EventsPage(
        events: const [],
        online: true,
        loading: false,
        onOpenChat: () => chatOpened = true,
      )));
      await tester.pump();
      expect(find.text('Event muncul saat agent sedang bekerja'),
          findsOneWidget);
      expect(find.byKey(const Key('btn-events-open-chat')), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn-events-open-chat')));
      expect(chatOpened, isTrue);
    });

    testWidgets('Judul halaman terlokalisasi (route label)', (tester) async {
      await tester.pumpWidget(_wrapL10n(EventsPage(
        events: const [],
        online: true,
        loading: false,
      )));
      await tester.pump();
      expect(find.text('Peristiwa'), findsOneWidget);
    });
  });
}
