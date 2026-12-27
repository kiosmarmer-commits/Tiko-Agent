import 'package:agent_flutter/app/app_routes.dart';
import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/shell/desktop_shell.dart';
import 'package:agent_flutter/ui/pages/shell_pages.dart';
import 'package:agent_flutter/ui/teams_view.dart';
import 'package:agent_flutter/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Golden test layar inti GUI — anti-regresi tema dan tata letak.
///
/// Dirender memakai tema asli aplikasi (TikoTheme) pada viewport desktop
/// 1400x900 @ dpr 1.0 agar PNG golden merepresentasikan tampilan runtime.
/// Setiap layar dicatat pada dua varian tema (gelap = default AppSettings,
/// terang = themeMode terang) agar regresi kontras light mode terdeteksi CI.
/// Ikon Material digambar sebagai kotak solid oleh font FlutterTest —
/// deterministik, bukan regresi.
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

  Widget desktopShellChild() => DesktopShell(
    selected: AppRoute.chat,
    onSelect: (_) {},
    child: const SizedBox(),
  );

  Widget approvalsChild() => ApprovalsPage(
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
  );

  // Relatif ke hari ini agar label umur dan grup tidak berubah seiring tanggal.
  String ago(int days, [int minutes = 0]) => DateTime.now()
      .subtract(Duration(days: days, minutes: minutes))
      .toUtc()
      .toIso8601String();

  Widget sessionsChild() => SessionsPage(
    sessions: [
      SessionSummary(
        id: 'flutter:default',
        title: 'Sesi utama',
        channel: 'desktop',
        updatedAt: ago(3),
        createdAt: ago(3, 10),
        turns: 12,
        provider: 'mistral',
        model: 'mistral-large',
        pinned: true,
      ),
      SessionSummary(
        id: 'flutter:refactor',
        title: 'Refactor agent_tools',
        channel: 'desktop',
        updatedAt: ago(3, 40),
        createdAt: ago(3, 70),
        turns: 6,
        provider: 'mistral',
        model: 'mistral-large',
      ),
      SessionSummary(
        id: 'flutter:arsip',
        title: 'Riset MCP eksternal',
        channel: 'desktop',
        updatedAt: ago(4),
        createdAt: ago(4, 60),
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
  );

  Widget moreChild() => MorePage(
    entries: visibleRoutes(advanced: true),
    onOpenRoute: (_) {},
    pendingApprovals: 2,
    approvalsLoaded: true,
    approvalStatusUnavailable: false,
    online: true,
  );

  Widget teamsChild() => TeamsPage(
    teams: const [
      TeamDoc(
        id: 'marketing',
        name: 'Tim Marketing',
        description: 'Kampanye produk',
        members: [
          TeamMemberInfo(
            id: 'planner',
            prompt: 'Buat rencana',
            role: 'planner',
          ),
        ],
      ),
    ],
    online: true,
    loading: false,
    onRefresh: null,
  );

  final screens = <(String, Widget Function(), Brightness)>[
    ('desktop_shell_dark.png', desktopShellChild, Brightness.dark),
    ('desktop_shell_light.png', desktopShellChild, Brightness.light),
    ('approvals_page_dark.png', approvalsChild, Brightness.dark),
    ('approvals_page_light.png', approvalsChild, Brightness.light),
    ('sessions_page_dark.png', sessionsChild, Brightness.dark),
    ('sessions_page_light.png', sessionsChild, Brightness.light),
    ('more_page_dark.png', moreChild, Brightness.dark),
    ('more_page_light.png', moreChild, Brightness.light),
    ('teams_page_dark.png', teamsChild, Brightness.dark),
    ('teams_page_light.png', teamsChild, Brightness.light),
  ];

  for (final (name, child, brightness) in screens) {
    testWidgets('$name: anti-regresi tema dan tata letak', (tester) async {
      await pumpGolden(tester, child(), name, brightness: brightness);
    });
  }
}
