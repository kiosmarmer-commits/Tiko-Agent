import 'dart:math' as math;

import 'package:agent_flutter/app/app_routes.dart';
import 'package:agent_flutter/app/route_labels.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/shell/desktop_shell.dart';
import 'package:agent_flutter/shell/mobile_shell.dart';
import 'package:agent_flutter/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Label yang dirender shell: tanpa delegates, locOf fallback ke Bahasa
/// Indonesia — sama dengan runtime test.
final _idLoc = lookupAppLocalizations(const Locale('id'));
String _label(AppRouteInfo entry) => routeLabel(_idLoc, entry.route);

void main() {
  group('GUI-P0-01: route map tunggal', () {
    test('setiap route punya label, ikon, dan tidak ada duplikat', () {
      final routes = kAppRoutes.map((e) => e.route).toSet();
      expect(routes.length, kAppRoutes.length);
      expect(routes, containsAll(AppRoute.values));
      for (final entry in kAppRoutes) {
        expect(entry.label, isNotEmpty);
        expect(entry.route.label, entry.label);
      }
      expect(kAppRoutes.first.route, AppRoute.chat);
    });

    test('label domain sama lintas platform: route admin dikelompokkan di More', () {
      final primary = kMobilePrimaryRoutes;
      expect(primary.length, 4);
      expect(primary.map((e) => e.route),
          [AppRoute.chat, AppRoute.dashboard, AppRoute.approvals,
              AppRoute.runs]);
      final grouped = kAppRoutes
          .where((e) => !e.primaryOnMobile)
          .map((e) => e.route)
          .toSet();
      expect(
          grouped,
          {AppRoute.tasks, AppRoute.skills, AppRoute.lessons,
              AppRoute.training,
              AppRoute.bots, AppRoute.teams, AppRoute.research,
              AppRoute.providers,
              AppRoute.plugins, AppRoute.channels, AppRoute.smartHome,
              AppRoute.automations,
              AppRoute.security, AppRoute.audit, AppRoute.governance,
              AppRoute.deviceAuth, AppRoute.artifacts,
              AppRoute.surfaces, AppRoute.sessions, AppRoute.memory,
              AppRoute.events, AppRoute.logs, AppRoute.hooks,
              AppRoute.toolHooks, AppRoute.agentConfig,
              AppRoute.integrations, AppRoute.listingDraft,
              AppRoute.settings, AppRoute.mission,
              AppRoute.missionBoard, AppRoute.swarm,
              AppRoute.mcpMarketplace});
    });
  });

  group('GUI-P0-01: DesktopShell dari route map', () {
    testWidgets('sidebar menampilkan rel Kerja/Memori dan Sistem dilipat',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DesktopShell(
            selected: AppRoute.chat,
            onSelect: (_) {},
            child: const SizedBox(),
          ),
        ),
      ));
      await tester.pump();

      expect(find.byType(NavigationRail), findsNothing);
      // Rel percakapan (laporan Grok §1): antrian Kerja di depan.
      expect(find.text(_idLoc.railWork), findsOneWidget);
      for (final label in ['Chat', 'Workspace', 'Approvals', 'Tugas',
          'Riset', 'Aktivitas', 'Run tim']) {
        expect(find.text(label), findsOneWidget);
      }
      // Route non-Kerja tersimpan di belakang 'Jelajahi'.
      expect(find.text('Riwayat chat'), findsNothing);
      await tester.ensureVisible(find.text('Jelajahi'));
      await tester.tap(find.text('Jelajahi'));
      await tester.pump();
      expect(find.text('Riwayat chat'), findsOneWidget);
      expect(find.text('Pengaturan'), findsOneWidget);
    });

    testWidgets('tap destinasi memanggil onSelect dengan route yang tepat',
        (tester) async {
      AppRoute? picked;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DesktopShell(
            selected: AppRoute.chat,
            onSelect: (r) => picked = r,
            child: const SizedBox(),
          ),
        ),
      ));
      await tester.pump();

      await tester.tap(find.text('Approvals'));
      await tester.pump();
      expect(picked, AppRoute.approvals);
    });

    testWidgets('GUI-P0-06: badge approval pending tampil saat > 0',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DesktopShell(
            selected: AppRoute.chat,
            onSelect: (_) {},
            pendingApprovals: 3,
            child: const SizedBox(),
          ),
        ),
      ));
      await tester.pump();

      expect(find.byType(Badge), findsOneWidget);
      expect(find.descendant(
        of: find.byType(Badge),
        matching: find.text('3'),
      ), findsOneWidget);
    });

    testWidgets('GUI-P0-06: tanpa pending, badge tidak tampil',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DesktopShell(
            selected: AppRoute.chat,
            onSelect: (_) {},
            child: const SizedBox(),
          ),
        ),
      ));
      await tester.pump();
      expect(find.byType(Badge), findsNothing);
    });
  });

  group('GUI-P0-01: MobileShell dari route map', () {
    testWidgets('bottom bar menampilkan route primer + More', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MobileShell(
            selected: AppRoute.chat,
            onSelect: (_) {},
            child: const SizedBox(),
          ),
        ),
      ));
      await tester.pump();

      expect(find.byType(NavigationBar), findsOneWidget);
      for (final entry in kMobilePrimaryRoutes) {
        expect(find.text(_label(entry)), findsOneWidget);
      }
      expect(find.text(_idLoc.navMore), findsOneWidget);
      // Approvals kini route primer (laporan Grok §6): 4 primer + More.
      expect(find.byType(NavigationDestination), findsNWidgets(5));
      expect(find.text('Approvals'), findsOneWidget);
      expect(find.text('Memori'), findsNothing);
      expect(find.text('Pengaturan'), findsNothing);
    });

    testWidgets('tap More mengirim null, tap Chat mengirim route',
        (tester) async {
      AppRoute? picked;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MobileShell(
            selected: null,
            onSelect: (r) => picked = r,
            child: const SizedBox(),
          ),
        ),
      ));
      await tester.pump();

      await tester.tap(find.text(_idLoc.navMore));
      await tester.pump();
      expect(picked, isNull);

      await tester.tap(find.text(_label(kAppRoutes.first)));
      await tester.pump();
      expect(picked, AppRoute.chat);
    });

    testWidgets('GUI-P0-06: badge approval pending tampil pada More',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MobileShell(
            selected: AppRoute.chat,
            onSelect: (_) {},
            pendingApprovals: 2,
            child: const SizedBox(),
          ),
        ),
      ));
      await tester.pump();

      final moreDestination = find.ancestor(
        of: find.text(_idLoc.navMore),
        matching: find.byType(NavigationDestination),
      );
      expect(moreDestination, findsOneWidget);
      expect(
        find.descendant(of: moreDestination, matching: find.byType(Badge)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: moreDestination, matching: find.text('2')),
        findsOneWidget,
      );
    });

    testWidgets('More signals unavailable approval status', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MobileShell(
            selected: AppRoute.chat,
            onSelect: (_) {},
            approvalStatusUnavailable: true,
            child: const SizedBox(),
          ),
        ),
      ));
      await tester.pump();

      final moreDestination = find.ancestor(
        of: find.text(_idLoc.navMore),
        matching: find.byType(NavigationDestination),
      );
      expect(
        find.descendant(of: moreDestination, matching: find.text('!')),
        findsOneWidget,
      );
    });
  });

  group('GUI-P0-01: design tokens', () {
    test('token permukaan & status punya varian dark/light berbeda', () {
          expect(SimpulTheme.raised(Brightness.dark),
              isNot(SimpulTheme.raised(Brightness.light)));
          expect(SimpulTheme.hover(Brightness.dark),
              isNot(SimpulTheme.hover(Brightness.light)));
          expect(SimpulTheme.selected(Brightness.dark),
              isNot(SimpulTheme.selected(Brightness.light)));
          expect(SimpulTheme.successColor(Brightness.dark),
              isNot(SimpulTheme.successColor(Brightness.light)));
          expect(SimpulTheme.infoColor(Brightness.dark),
              isNot(SimpulTheme.infoColor(Brightness.light)));
    });
    test('WCAG: token kritis lolos kontras AA (regresi audit v2)', () {
          // Rasio dihitung dengan formula luminans WCAG.
          double ratio(int fg, int bg) {
            double lin(int c) {
              final v = c / 255.0;
              return v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
            }
            double lum(int hex) => 0.2126 * lin((hex >> 16) & 255) +
                0.7152 * lin((hex >> 8) & 255) + 0.0722 * lin(hex & 255);
            final l1 = lum(fg); final l2 = lum(bg);
            return (l1 > l2 ? (l1 + 0.05) : (l2 + 0.05)) /
                (l1 > l2 ? (l2 + 0.05) : (l1 + 0.05));
          }
          // Sourcery: hitung dari token aktif, bukan warna hard-coded lama.
          final bgDark = SimpulTheme.background(Brightness.dark).toARGB32();
          final bgLight = SimpulTheme.background(Brightness.light).toARGB32();
          // 1.4.3 teks: >= 4.5:1 — warn light (#8A6306) = 5.02:1.
          expect(SimpulTheme.warning(Brightness.light).toARGB32(), 0xFF8A6306);
          expect(
            ratio(0x8A6306, bgLight),
            greaterThanOrEqualTo(4.5),
          );
          // 1.4.11 non-text: outline HC >= 3:1 — dark #787E70 = 4.95:1,
          // light #6B7280 = 4.47:1 (regresi: nilai lama 2.41:1/3.07:1).
          expect(
            SimpulTheme.outline(Brightness.dark, highContrast: true).toARGB32(),
            0xFF787E70,
          );
          expect(
            SimpulTheme.outline(Brightness.light, highContrast: true).toARGB32(),
            0xFF6B7280,
          );
          expect(
            ratio(
              SimpulTheme.outline(Brightness.dark, highContrast: true).toARGB32(),
              bgDark,
            ),
            greaterThanOrEqualTo(3.0),
          );
          expect(
            ratio(
              SimpulTheme.outline(Brightness.light, highContrast: true).toARGB32(),
              bgLight,
            ),
            greaterThanOrEqualTo(3.0),
          );
          // 1.4.3 aksen sebagai teks: simpulAccentText dijamin >= 4.5:1
          // terhadap surface tema (aksen bawa #2A9D8F hanya 3.06:1 di light).
          // Warna terbaca dari TextButtonTheme (memakai accentForeground
          // yang sama dengan getter simpulAccentText).
          double accentTextRatio(Brightness brightness) {
            final theme = TikoTheme.theme(brightness, const Color(0xFF2A9D8F));
            final resolved = theme.textButtonTheme.style?.foregroundColor
                ?.resolve(const {});
            expect(resolved, isNotNull);
            final surface = SimpulTheme.surface(brightness).toARGB32() & 0xFFFFFF;
            return ratio(resolved!.toARGB32() & 0xFFFFFF, surface);
          }
          expect(accentTextRatio(Brightness.light), greaterThanOrEqualTo(4.5));
          expect(accentTextRatio(Brightness.dark), greaterThanOrEqualTo(4.5));
    });
    test('skala spacing, radius, dan tipografi tersedia', () {
          expect(SimpulTheme.xxxl, 32.0);
          expect(SimpulTheme.radiusSmall, 8.0);
          expect(SimpulTheme.radiusLarge, 16.0);
          expect(SimpulTheme.display.fontSize, 28);
          expect(SimpulTheme.pageTitle.fontSize, 22);
          expect(SimpulTheme.sectionTitle.fontSize, 16);
          expect(SimpulTheme.body.fontSize, 16);
          expect(SimpulTheme.caption.fontSize, 12);
    });
  });
}
