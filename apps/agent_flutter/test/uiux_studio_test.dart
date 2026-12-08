import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/pages/shell_pages.dart';
import 'package:agent_flutter/ui/settings_store.dart';
import 'package:agent_flutter/ui/theme.dart';
import 'package:agent_flutter/ui/uiux_studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// UIUX-41: density setting, galeri Studio UI, dan alur approval
/// "selalu izinkan tool di sesi ini".
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('UIUX-41: density tersimpan & dimuat ulang dari preferences', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    expect(AppSettings().uiDensity, TikoUiDensity.comfortable);
    await AppSettings(uiDensity: TikoUiDensity.compact).save();
    final loaded = await AppSettings.load();
    expect(loaded.uiDensity, TikoUiDensity.compact);
  });

  testWidgets('UIUX-41: Studio UI merender galeri & toggle density ter-wiring', (
    tester,
  ) async {
    TikoUiDensity? changed;
    await tester.pumpWidget(
      MaterialApp(
        theme: TikoTheme.theme(Brightness.dark, TikoTheme.accent),
        home: Scaffold(
          body: ComponentGalleryPage(
            density: TikoUiDensity.comfortable,
            onDensityChanged: (d) => changed = d,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('gallery-density')), findsOneWidget);
    await tester.tap(find.byKey(const Key('gallery-density-compact')));
    await tester.pump();
    expect(changed, TikoUiDensity.compact);
  });

  testWidgets('UIUX-41: long-press approval → selalu izinkan tool di sesi ini', (
    tester,
  ) async {
    final decided = <(String, bool)>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        theme: TikoTheme.theme(Brightness.dark, TikoTheme.accent),
        home: Scaffold(
          body: ApprovalsPage(
            approvals: const [
              ApprovalSummary(
                id: 'ap-1',
                tool: 'write_file',
                risk: 'high',
                args: '{}',
                state: 'pending',
                actor: 'agent',
                createdAt: '2026-12-20T08:00:00Z',
              ),
            ],
            online: true,
            loading: false,
            onRefresh: () async {},
            onDecide: (id, ok) async => decided.add((id, ok)),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.longPress(find.text('write_file · high'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('opt-approval-always-allow')));
    await tester.pump();
    expect(decided, contains(('ap-1', true)));
    // Bersihkan timer SnackBar agar testWidgets tidak menggantung.
    await tester.pump(const Duration(seconds: 5));
  });
}
