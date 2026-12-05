import 'package:agent_flutter/ui/page_header.dart';
import 'package:agent_flutter/ui/settings_view.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// UI-UX-01/02: asersi aksesibilitas otomatis untuk text scaling tinggi —
/// menggantikan verifikasi manual docs/16 §2 (komponen tidak boleh overflow
/// pada textScaler 1.6; test pixel-golden sengaja TIDAK dipakai karena font
/// berbeda antar-OS runner CI membuat golden flaky).
void main() {
  testWidgets('PageHeader tanpa overflow pada textScaler 1.6', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: Scaffold(
            body: Column(
              children: [
                PageHeader(
                  title: 'Judul halaman yang cukup panjang',
                  subtitle: 'subtitle panjang untuk uji ellipsis',
                  online: true,
                ),
                Expanded(child: SizedBox()),
              ],
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('SettingsView tanpa overflow pada textScaler 1.6', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: Scaffold(
            body: SettingsView(
              settings: AppSettings(),
              baseUrl: 'http://127.0.0.1:8787',
              token: '',
              online: false,
              onConnect: ({required base, required tok}) async {},
              onSettingsChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
