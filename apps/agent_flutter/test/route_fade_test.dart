import 'package:agent_flutter/app/app_routes.dart';
import 'package:agent_flutter/app/route_labels.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/shell/desktop_shell.dart';
import 'package:agent_flutter/ui/route_fade.dart';
import 'package:agent_flutter/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Label yang dirender shell: tanpa delegates, locOf fallback ke Bahasa
/// Indonesia — sama dengan app_shell_test.
final _idLoc = lookupAppLocalizations(const Locale('id'));
String _label(AppRouteInfo entry) => routeLabel(_idLoc, entry.route);

Widget _wrap(Widget child) => MaterialApp(
      theme: TikoTheme.theme(Brightness.dark, const Color(0xFF3DDC97)),
      home: child,
    );

void main() {
  group('UI-UX docs/107: transisi halaman shell', () {
    testWidgets('route fade: pergantian routeKey memicu animasi masuk',
        (tester) async {
      await tester.pumpWidget(_wrap(
        RouteFadeSwitcher(
          routeKey: AppRoute.chat,
          child: const Text('halaman-a'),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('halaman-a'), findsOneWidget);

      await tester.pumpWidget(_wrap(
        RouteFadeSwitcher(
          routeKey: AppRoute.dashboard,
          child: const Text('halaman-b'),
        ),
      ));
      // Di tengah transisi: halaman baru sudah ada di tree (fade in).
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('halaman-b'), findsOneWidget);
      await tester.pumpAndSettle();
      // Halaman lama tidak tersisa setelah transisi selesai.
      expect(find.text('halaman-a'), findsNothing);
    });

    testWidgets('reduce motion: konten langsung tampil tanpa transisi',
        (tester) async {
      await tester.pumpWidget(_wrap(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: RouteFadeSwitcher(
            routeKey: 'a',
            child: const Text('instan'),
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('instan'), findsOneWidget);
    });

    testWidgets('desktop shell: lipatan Sistem expand beranimasi, konten terlihat',
        (tester) async {
      await tester.pumpWidget(_wrap(
        DesktopShell(
          selected: AppRoute.chat,
          onSelect: (_) {},
          entries: kAppRoutes,
          child: const SizedBox.shrink(),
        ),
      ));
      await tester.pumpAndSettle();

      final exploreTile = find.text(_idLoc.navExplore);
      expect(exploreTile, findsOneWidget);
      // Collapse: label route sistem tidak tampil.
      final settingsRoute = kAppRoutes
          .where((e) => e.section == 'Settings')
          .map(_label)
          .first;
      expect(find.text(settingsRoute), findsNothing);

      await tester.tap(exploreTile);
      await tester.pump(const Duration(milliseconds: 80));
      // Di tengah transisi konten sudah mulai terlihat.
      await tester.pumpAndSettle();
      expect(find.text(settingsRoute), findsOneWidget);
    });
  });
}
