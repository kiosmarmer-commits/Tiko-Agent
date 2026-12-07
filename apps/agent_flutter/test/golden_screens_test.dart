import 'package:agent_flutter/app/app_routes.dart';
import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/shell/desktop_shell.dart';
import 'package:agent_flutter/ui/pages/shell_pages.dart';
import 'package:agent_flutter/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Golden test layar inti GUI — anti-regresi tema dan tata letak.
///
/// Dirender memakai tema asli aplikasi (TikoTheme, mode gelap = default
/// AppSettings) pada viewport desktop 1400x900 @ dpr 1.0 agar PNG golden
/// merepresentasikan tampilan runtime. Ikon Material digambar sebagai kotak
/// solid oleh font FlutterTest — deterministik, bukan regresi.
void main() {
  setUpAll(() {
    debugDisableShadows = true;
  });
  tearDownAll(() {
    debugDisableShadows = false;
  });

  Future<void> pumpGolden(
    WidgetTester tester,
    Widget child,
    String golden, {
    Brightness brightness = Brightness.dark,
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        theme: TikoTheme.theme(brightness, TikoTheme.accent),
        darkTheme: TikoTheme.theme(Brightness.dark, TikoTheme.accent),
        scrollBehavior: const TikoScrollBehavior(),
        home: Scaffold(body: child),
      ),
    );
    await tester.pump();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$golden'),
    );
  }

  testWidgets('DesktopShell: sidebar menu primer dan tools', (tester) async {
    await pumpGolden(
      tester,
      DesktopShell(
        selected: AppRoute.chat,
        onSelect: (_) {},
        child: const SizedBox(),
      ),
      'desktop_shell_dark.png',
    );
  });

  testWidgets('ApprovalsPage: daftar approval pending dan selesai', (
    tester,
  ) async {
    await pumpGolden(
      tester,
      ApprovalsPage(
        approvals: const [
          ApprovalSummary(
            id: 'ap-1',
            tool: 'write_file',
            risk: 'high',
            args: '{"path": "/tmp/laporan.txt"}',
            state: 'pending',
            actor: 'agent',
            createdAt: '2026-12-20T08:00:00Z',
          ),
          ApprovalSummary(
            id: 'ap-2',
            tool: 'run_shell',
            risk: 'medium',
            args: '{"cmd": "flutter test"}',
            state: 'pending',
            actor: 'agent',
            createdAt: '2026-12-20T08:05:00Z',
          ),
          ApprovalSummary(
            id: 'ap-3',
            tool: 'web_fetch',
            risk: 'low',
            args: '{"url": "https://example.com"}',
            state: 'approved',
            actor: 'user',
            createdAt: '2026-12-20T07:00:00Z',
          ),
        ],
        online: true,
        loading: false,
        onRefresh: () async {},
        onDecide: (_, _) async {},
      ),
      'approvals_page_dark.png',
    );
  });

  testWidgets('SessionsPage: daftar sesi dengan pin dan arsip', (tester) async {
    await pumpGolden(
      tester,
      SessionsPage(
        sessions: const [
          SessionSummary(
            id: 'flutter:default',
            title: 'Sesi utama',
            channel: 'desktop',
            updatedAt: '2026-12-20T08:10:00Z',
            createdAt: '2026-12-20T08:00:00Z',
            turns: 12,
            provider: 'mistral',
            model: 'mistral-large',
            pinned: true,
          ),
          SessionSummary(
            id: 'flutter:refactor',
            title: 'Refactor agent_tools',
            channel: 'desktop',
            updatedAt: '2026-12-20T07:30:00Z',
            createdAt: '2026-12-20T07:00:00Z',
            turns: 6,
            provider: 'mistral',
            model: 'mistral-large',
          ),
          SessionSummary(
            id: 'flutter:arsip',
            title: 'Riset MCP eksternal',
            channel: 'desktop',
            updatedAt: '2026-12-19T18:00:00Z',
            createdAt: '2026-12-19T17:00:00Z',
            turns: 3,
            provider: 'mistral',
            model: 'mistral-large',
            archived: true,
          ),
        ],
        current: 'flutter:default',
        online: true,
        loading: false,
        error: null,
        onRefresh: () async {},
        onNewChat: () {},
        onSelect: (_) {},
        onRename: (_, _) async {},
        onDelete: (_) async {},
        onTogglePin: (_, _) async {},
        onToggleArchive: (_, _) async {},
        onDuplicate: (_) async {},
        onExport: (_, _) async {},
        onBulkDelete: (_) async {},
      ),
      'sessions_page_dark.png',
    );
  });

  testWidgets('MorePage: menu lengkap dengan pencarian dan badge approval', (
    tester,
  ) async {
    await pumpGolden(
      tester,
      MorePage(
        entries: visibleRoutes(advanced: true),
        onOpenRoute: (_) {},
        pendingApprovals: 2,
        approvalsLoaded: true,
        approvalStatusUnavailable: false,
        online: true,
      ),
      'more_page_dark.png',
    );
  });
}
