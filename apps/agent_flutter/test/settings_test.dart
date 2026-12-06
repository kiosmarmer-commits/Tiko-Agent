import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/settings_store.dart';
import 'package:agent_flutter/ui/settings_view.dart';
import 'package:agent_flutter/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('AppSettings roundtrip menyimpan tema, aksen, dan perilaku', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = AppSettings(
      themeMode: ThemeMode.light,
      accent: AppSettings.accents[2],
      ollamaHost: 'http://ollama:11434',
      vaultPath: '/vault',
      autoLockMinutes: 15,
      language: 'en',
    );
    await settings.save();

    final loaded = await AppSettings.load();
    expect(loaded.themeMode, ThemeMode.light);
    expect(loaded.accent.toARGB32(), AppSettings.accents[2].toARGB32());
    expect(loaded.ollamaHost, 'http://ollama:11434');
    expect(loaded.vaultPath, '/vault');
    expect(loaded.autoLockMinutes, 15);
    expect(loaded.language, 'en');
  });

  test('AppSettings default bahasa Indonesia', () async {
    SharedPreferences.setMockInitialValues({});
    final loaded = await AppSettings.load();
    expect(loaded.language, 'id');
  });

  test('GUI-P0-05: AppSettings tidak menyimpan bearer token ke preferences', () async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings(
      themeMode: ThemeMode.light,
      accent: AppSettings.accents[1],
      vaultPath: '/vault',
    ).save();

    final prefs = await SharedPreferences.getInstance();
    final secretLike = prefs.getKeys().where(
      (key) => key.toLowerCase().contains('token') || key.toLowerCase().contains('secret'),
    );
    expect(secretLike, isEmpty);
  });

  test('AppSettings default: dark, aksen default, auto-lock mati', () async {
    SharedPreferences.setMockInitialValues({});
    final loaded = await AppSettings.load();
    expect(loaded.themeMode, ThemeMode.dark);
    expect(loaded.accent.toARGB32(), SimpulTheme.accent.toARGB32());
    expect(loaded.autoLockMinutes, 0);
  });

  test('UI-UX-01: AppSettings.textScale roundtrip dan clamp 0.85-1.3', () async {
    SharedPreferences.setMockInitialValues({});
    final saved = AppSettings(textScale: 1.15);
    await saved.save();
    final loaded = await AppSettings.load();
    expect(loaded.textScale, 1.15);
    expect(saved.textScale, 1.15);
  });

  test('UI-UX-01: textScale di luar rentang di-clamp saat load dan copyWith',
      () async {
    SharedPreferences.setMockInitialValues({'ui.textScale': 2.5});
    expect((await AppSettings.load()).textScale, 1.3);

    SharedPreferences.setMockInitialValues({'ui.textScale': 0.1});
    expect((await AppSettings.load()).textScale, 0.85);

    SharedPreferences.setMockInitialValues({});
    expect(AppSettings().copyWith(textScale: 9.9).textScale, 1.3);
    expect(AppSettings().copyWith(textScale: -1).textScale, 0.85);
    expect(AppSettings().textScale, 1.0);
  });

  test('M3 (docs/30): AppSettings.activeProfile roundtrip', () async {
    SharedPreferences.setMockInitialValues({});
    final saved = AppSettings(activeProfile: 'kerja');
    await saved.save();
    final loaded = await AppSettings.load();
    expect(loaded.activeProfile, 'kerja');

    SharedPreferences.setMockInitialValues({});
    expect((await AppSettings.load()).activeProfile, '');
  });

  test('M3 (docs/30): AppSettings.copyWith activeProfile', () {
    final base = AppSettings();
    expect(base.activeProfile, '');
    expect(base.copyWith(activeProfile: 'pribadi').activeProfile, 'pribadi');
    expect(base.copyWith().activeProfile, '');
  });

  test('M4 (docs/30): AppSettings.rememberToken roundtrip, default off', () async {
    SharedPreferences.setMockInitialValues({});
    expect((await AppSettings.load()).rememberToken, isFalse);

    final saved = AppSettings(rememberToken: true);
    await saved.save();
    expect((await AppSettings.load()).rememberToken, isTrue);

    expect(AppSettings().copyWith(rememberToken: true).rememberToken, isTrue);
    expect(AppSettings().copyWith().rememberToken, isFalse);
  });

  testWidgets('UI-UX-01: SettingsView menyediakan pilihan ukuran teks',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var latest = AppSettings();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: SettingsView(
            settings: latest,
            baseUrl: 'http://127.0.0.1:8787',
            token: '',
            online: false,
            onConnect: ({required base, required tok}) async {},
            onSettingsChanged: (next) => latest = next,
          ),
        ),
      ),
    );

    expect(find.text('Ukuran teks'), findsOneWidget);
    await tester.tap(find.text('Besar'));
    await tester.pump();
    expect(latest.textScale, 1.15);

    await tester.tap(find.text('Kecil'));
    await tester.pump();
    expect(latest.textScale, 0.85);
  });

  test('P0.2 aksesibilitas: AppSettings.highContrast roundtrip, default off', () async {
    SharedPreferences.setMockInitialValues({});
    expect((await AppSettings.load()).highContrast, isFalse);

    final saved = AppSettings(highContrast: true);
    await saved.save();
    expect((await AppSettings.load()).highContrast, isTrue);

    expect(AppSettings().copyWith(highContrast: true).highContrast, isTrue);
    expect(AppSettings().copyWith().highContrast, isFalse);
  });

  testWidgets('P0.2 aksesibilitas: SettingsView toggle kontras tinggi',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var latest = AppSettings();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: SettingsView(
            settings: latest,
            baseUrl: 'http://127.0.0.1:8787',
            token: '',
            online: false,
            onConnect: ({required base, required tok}) async {},
            onSettingsChanged: (next) => latest = next,
          ),
        ),
      ),
    );

    final toggle = find.byKey(const Key('settings-high-contrast'));
    expect(toggle, findsOneWidget);
    await tester.tap(toggle);
    await tester.pump();
    expect(latest.highContrast, isTrue);
  });

  test('P0.2 aksesibilitas: tema kontras tinggi memperkuat outline & muted', () {
    final accent = AppSettings.accents[1];
    final normal = SimpulTheme.theme(Brightness.dark, accent);
    final hc = SimpulTheme.theme(Brightness.dark, accent, highContrast: true);
    expect(
      hc.colorScheme.outline.toARGB32(),
      isNot(normal.colorScheme.outline.toARGB32()),
    );
    final lightNormal = SimpulTheme.theme(Brightness.light, accent);
    final lightHc = SimpulTheme.theme(Brightness.light, accent, highContrast: true);
    expect(
      lightHc.colorScheme.outline.toARGB32(),
      isNot(lightNormal.colorScheme.outline.toARGB32()),
    );
  });

  test('SimpulTheme.theme menghasilkan brightness dan aksen yang diminta', () {
    final dark = SimpulTheme.theme(Brightness.dark, AppSettings.accents[1]);
    expect(dark.brightness, Brightness.dark);
    expect(dark.colorScheme.primary.toARGB32(), AppSettings.accents[1].toARGB32());
    final light = SimpulTheme.theme(Brightness.light, SimpulTheme.accent);
    expect(light.scaffoldBackgroundColor, SimpulTheme.bgLight);
  });

  testWidgets('SettingsView merender tiga seksi dan merespons perubahan tema',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var latest = AppSettings();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: SettingsView(
            settings: latest,
            baseUrl: 'http://127.0.0.1:8787',
            token: 'tok',
            online: false,
            onConnect: ({required base, required tok}) {},
            onSettingsChanged: (next) => latest = next,
          ),
        ),
      ),
    );
    expect(find.text('Tampilan'), findsOneWidget);
    expect(find.text('Koneksi'), findsOneWidget);

    await tester.tap(find.text('Terang'));
    await tester.pump();
    expect(latest.themeMode, ThemeMode.light);

    // Seksi 'Perilaku' ada di bawah baris bahasa baru — scroll sampai tampak.
    await tester.scrollUntilVisible(
      find.text('Perilaku'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(find.text('Perilaku'), findsOneWidget);
  });

  testWidgets('SettingsView menampilkan feedback saat koneksi diperbarui',
      (tester) async {
    // ListView mem-build child secara lazy: scrollUntilVisible hanya menjamin
    // tombol ada di tree (cache extent), belum hit-testable. Permukaan besar
    // membuat tombol sepenuhnya terlihat sehingga tap tepat sasaran.
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        home: Scaffold(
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
    );

    await tester.scrollUntilVisible(
      find.text('Simpan & hubungkan'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan & hubungkan'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Konfigurasi diperbarui'), findsOneWidget);
  });

  testWidgets('GUI-P1-08: scope terpisah — caption perangkat/kredensial/daemon',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: SettingsView(
            settings: AppSettings(),
            baseUrl: 'http://127.0.0.1:8787',
            token: 'tok',
            online: false,
            onConnect: ({required base, required tok}) {},
            onSettingsChanged: (_) {},
            daemonStatus: {
              'ok': true,
              'version': '1.2.3',
              'provider': 'mock-1',
              'memory': 'sqlite',
              'safe_mode': true,
              'sandbox': 'process',
              'resource_profile': 'laptop',
            },
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('Perangkat'), findsWidgets);
    expect(find.textContaining('Kredensial'), findsOneWidget);

    await tester.dragUntilVisible(
      find.text('Versi'),
      find.byType(ListView),
      const Offset(0, -250),
    );
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Konfigurasi daemon'),
      find.byType(ListView),
      const Offset(0, -300),
    );
    await tester.pump();

    expect(find.text('Konfigurasi daemon'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pump();

    expect(find.textContaining('read-only'), findsWidgets);
    expect(find.text('Daemon \u2014 status runtime'), findsOneWidget);
    expect(find.text('1.2.3'), findsOneWidget);
    expect(find.text('mock-1'), findsOneWidget);
    expect(find.text('true'), findsOneWidget);
    expect(find.textContaining('Config immutable'), findsOneWidget);
  });

  testWidgets('fase 56 fase E: agent_monitor menambah baris twin + deliberasi',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: SettingsView(
            settings: AppSettings(),
            baseUrl: 'http://127.0.0.1:8787',
            token: 'tok',
            online: false,
            onConnect: ({required base, required tok}) {},
            onSettingsChanged: (_) {},
            daemonStatus: {
              'ok': true,
              'version': '1.2.3',
              'provider': 'mock-1',
              'memory': 'sqlite',
              'safe_mode': true,
              'sandbox': 'process',
              'resource_profile': 'laptop',
              'agent_monitor': {
                'adversarial_twin': {
                  'enabled': true,
                  'calls_today': 2,
                  'max_calls_per_day': 7,
                },
                'deliberation': {'enabled': false},
              },
            },
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.dragUntilVisible(
      find.text('Daemon \u2014 status runtime'),
      find.byType(ListView),
      const Offset(0, -250),
    );
    await tester.pump();

    expect(find.text('Daemon \u2014 status runtime'), findsOneWidget);
    expect(find.text('Twin adversarial'), findsOneWidget);
    expect(find.text('true (2/7)'), findsOneWidget);
    expect(find.text('Deliberasi'), findsOneWidget);
    expect(find.text('false'), findsOneWidget);
  });

  testWidgets('GUI-P1-08: toggle visibilitas bearer token', (tester) async {
    SharedPreferences.setMockInitialValues({});
    // ListView lazy: ikon visibility harus benar-benar ter-build agar
    // hit-testable (pola permukaan besar seperti test feedback koneksi).
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: SettingsView(
            settings: AppSettings(),
            baseUrl: 'http://127.0.0.1:8787',
            token: 'secret-token-123',
            online: false,
            onConnect: ({required base, required tok}) {},
            onSettingsChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);

    await tester.tap(find.byIcon(Icons.visibility_outlined));
    await tester.pump();

    expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
    expect(find.text('secret-token-123'), findsOneWidget);
  });

  testWidgets('M3 (docs/30): dropdown profil tampil dan memilih profil',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var latest = AppSettings();
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: SettingsView(
            settings: latest,
            baseUrl: 'http://127.0.0.1:8787',
            token: '',
            online: false,
            onConnect: ({required base, required tok}) async {},
            onSettingsChanged: (next) => latest = next,
            profileNames: ['kerja', 'pribadi'],
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('settings-profile')), findsOneWidget);
    expect(find.text('Profil'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('settings-profile')),
        matching: find.byType(DropdownButton<String>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('pribadi').last);
    await tester.pumpAndSettle();

    expect(latest.activeProfile, 'pribadi');
  });

  testWidgets('M3 (docs/30): tanpa profileNames dropdown tidak tampil',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        home: Scaffold(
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
    );

    expect(find.byKey(const Key('settings-profile')), findsNothing);
    expect(find.text('Profil'), findsNothing);
  });

  testWidgets('M4 (docs/30): toggle ingat-token memanggil onSettingsChanged',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var latest = AppSettings();
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: SettingsView(
            settings: latest,
            baseUrl: 'http://127.0.0.1:8787',
            token: '',
            online: false,
            onConnect: ({required base, required tok}) async {},
            onSettingsChanged: (next) => latest = next,
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('settings-remember-token')), findsOneWidget);
    expect(find.text('Ingat token (terenkripsi)'), findsOneWidget);

    final toggle = find.descendant(
      of: find.byKey(const Key('settings-remember-token')),
      matching: find.byType(Switch),
    );
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(latest.rememberToken, isTrue);

    // Simulasikan rebuild parent (settings baru dipass ulang) lalu matikan.
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: SettingsView(
            settings: latest,
            baseUrl: 'http://127.0.0.1:8787',
            token: '',
            online: false,
            onConnect: ({required base, required tok}) async {},
            onSettingsChanged: (next) => latest = next,
          ),
        ),
      ),
    );
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(latest.rememberToken, isFalse);
  });
}
