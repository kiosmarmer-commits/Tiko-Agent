import 'package:agent_flutter/app/app_routes.dart';
import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/shell/desktop_shell.dart';
import 'package:agent_flutter/ui/events_view.dart';
import 'package:agent_flutter/ui/page_header.dart';
import 'package:agent_flutter/ui/refresh_icon_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrapL10n(Widget child, {bool disableAnimations = false}) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('id'),
      home: disableAnimations
          ? MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Scaffold(body: child),
            )
          : Scaffold(body: child),
    );

void main() {
  group('UI-UX docs/111: transisi status lintas halaman', () {
    testWidgets('PageHeader: pill online↔offline crossfade label', (tester) async {
      await tester.pumpWidget(_wrapL10n(const PageHeader(
        title: 'T',
        subtitle: 'S',
        online: false,
      )));
      await tester.pump();
      expect(find.text('Offline'), findsOneWidget);

      await tester.pumpWidget(_wrapL10n(const PageHeader(
        title: 'T',
        subtitle: 'S',
        online: true,
      )));
      // Di tengah crossfade: label baru sudah ada di tree.
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('Online'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('PageHeader reduce motion: label langsung berganti',
        (tester) async {
      await tester.pumpWidget(_wrapL10n(
          const PageHeader(title: 'T', subtitle: 'S', online: false),
          disableAnimations: true));
      await tester.pump();
      await tester.pumpWidget(_wrapL10n(
          const PageHeader(title: 'T', subtitle: 'S', online: true),
          disableAnimations: true));
      await tester.pump();
      expect(find.text('Online'), findsOneWidget);
    });

    testWidgets('RefreshIconButton: ikon ↔ spinner saat refreshing',
        (tester) async {
      await tester.pumpWidget(_wrapL10n(const RefreshIconButton(
        onPressed: null,
        refreshing: false,
        tooltip: 'Muat ulang',
      )));
      await tester.pump();
      expect(find.byIcon(Icons.refresh_outlined), findsOneWidget);
      expect(find.byKey(const ValueKey('refresh-spin')), findsNothing);

      await tester.pumpWidget(_wrapL10n(const RefreshIconButton(
        onPressed: null,
        refreshing: true,
        tooltip: 'Muat ulang',
      )));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('refresh-spin')), findsOneWidget);
    });

    testWidgets('EventsPage: ikon per kategori event', (tester) async {
      const events = [
        RuntimeEvent(type: 'approval.pending'),
        RuntimeEvent(type: 'tool.error'),
        RuntimeEvent(type: 'mcp.connect'),
        RuntimeEvent(type: 'tool.start'),
        RuntimeEvent(type: 'turn.done'),
      ];
      await tester.pumpWidget(_wrapL10n(EventsPage(
        events: events,
        online: true,
        loading: false,
      )));
      await tester.pump();
      expect(find.byIcon(Icons.shield_outlined), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.byIcon(Icons.cable_outlined), findsOneWidget);
      expect(find.byIcon(Icons.handyman_outlined), findsOneWidget);
      expect(find.byIcon(Icons.bolt_outlined), findsOneWidget);
    });

    testWidgets('rail desktop: badge approval crossfade saat angka berubah',
        (tester) async {
      await tester.pumpWidget(_wrapL10n(DesktopShell(
        selected: AppRoute.approvals,
        onSelect: (_) {},
        pendingApprovals: 3,
        child: const SizedBox.shrink(),
      )));
      await tester.pump();
      expect(find.text('3'), findsOneWidget);

      await tester.pumpWidget(_wrapL10n(DesktopShell(
        selected: AppRoute.approvals,
        onSelect: (_) {},
        pendingApprovals: 5,
        child: const SizedBox.shrink(),
      )));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('5'), findsOneWidget);
    });
  });
}
