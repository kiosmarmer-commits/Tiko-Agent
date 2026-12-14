import 'dart:async';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/chat_controller.dart';
import 'package:agent_flutter/ui/dashboard_page.dart';
import 'package:agent_flutter/ui/onboarding_wizard.dart';
import 'package:agent_flutter/ui/pages/chat_page.dart';
import 'package:agent_flutter/ui/settings_store.dart';
import 'package:agent_flutter/ui/voice_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// UIUX-NEWUSER: pengujian fitur kemudahan pengguna baru — starter prompt
/// kontekstual, tombol log di banner offline, tombol cheatsheet di header,
/// lampiran file workspace, CTA "Kirim pesan pertama" onboarding, kartu
/// "Mulai di sini" di dashboard, dan setting terkait.
void main() {
  ChatController newChat() => ChatController(
    HttpAgentRepository(
      AgentApiClient(baseUrl: 'http://localhost:8787', token: 'test'),
    ),
    sessionKey: 'flutter:test',
  );

  Widget wrap(Widget child) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('id'),
    home: Scaffold(body: child),
  );

  Future<void> pumpChatPage(
    WidgetTester tester,
    ChatController chat, {
    List<String> extraStarterPrompts = const [],
    VoidCallback? onOpenLogs,
    VoidCallback? onOpenCheatsheet,
    Future<List<String>> Function(String dir)? onListWorkspace,
  }) async {
    await tester.pumpWidget(
      wrap(
        ChatPage(
          chat: chat,
          sessionKey: 'flutter:test',
          voice: VoiceService(),
          extraStarterPrompts: extraStarterPrompts,
          onOpenLogs: onOpenLogs,
          onOpenCheatsheet: onOpenCheatsheet,
          onListWorkspace: onListWorkspace,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('empty state chat menampilkan starter prompt kontekstual', (
    tester,
  ) async {
    final chat = newChat();
    chat.online = true;
    await pumpChatPage(
      tester,
      chat,
      extraStarterPrompts: ['Cek status otonomi sekarang.'],
    );
    expect(find.text('Cek status otonomi sekarang.'), findsOneWidget);
  });

  testWidgets('tombol log di banner offline memanggil callback', (tester) async {
    final chat = newChat();
    chat.messages.add({'role': 'user', 'text': 'halo'});
    var opened = false;
    await pumpChatPage(tester, chat, onOpenLogs: () => opened = true);
    expect(find.byKey(const Key('btn-banner-logs')), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn-banner-logs')));
    expect(opened, isTrue);
  });

  testWidgets('tombol log tidak dirender tanpa callback (golden-safe)', (
    tester,
  ) async {
    final chat = newChat();
    chat.messages.add({'role': 'user', 'text': 'halo'});
    await pumpChatPage(tester, chat);
    expect(find.byKey(const Key('btn-banner-logs')), findsNothing);
  });

  testWidgets('tombol cheatsheet di header chat memanggil callback', (
    tester,
  ) async {
    final chat = newChat();
    var opened = false;
    await pumpChatPage(tester, chat, onOpenCheatsheet: () => opened = true);
    await tester.tap(find.byKey(const Key('btn-shortcuts')));
    expect(opened, isTrue);
  });

  testWidgets('lampiran workspace menyisipkan token @file: ke composer', (
    tester,
  ) async {
    final chat = newChat();
    chat.online = true;
    await pumpChatPage(
      tester,
      chat,
      onListWorkspace: (dir) async => ['notes.txt', 'src/'],
    );
    await tester.tap(find.byKey(const Key('btn-attach-workspace')));
    await tester.pumpAndSettle();
    expect(find.text('notes.txt'), findsOneWidget);
    await tester.tap(find.text('notes.txt'));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField).first);
    expect(field.controller!.text, contains('@file:notes.txt'));
  });

  testWidgets('onboarding langkah akhir memanggil onComplete dan onStartChat', (
    tester,
  ) async {
    var completed = false;
    String? startedPrompt;
    await tester.pumpWidget(wrap(const SizedBox.shrink()));
    final context = tester.element(find.byType(Scaffold));
    unawaited(
      maybeShowOnboardingWizard(
        context,
        onboardingDone: false,
        caps: const CapabilitySnapshot(
          defaultProviderMock: true,
          groups: [],
        ),
        onComplete: () async => completed = true,
        onStartChat: (prompt) async => startedPrompt = prompt,
      ),
    );
    await tester.pumpAndSettle();

    // Tanpa langkah provider: 3 langkah (0..2), tekan "Lanjut" 2x.
    await tester.tap(find.text('Lanjut'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lanjut'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('onboarding-first-message')), findsOneWidget);
    await tester.tap(find.byKey(const Key('onboarding-first-message')));
    await tester.pumpAndSettle();
    expect(completed, isTrue);
    expect(
      startedPrompt,
      'Halo! Perkenalkan dirimu dan jelaskan singkat apa yang bisa kamu '
      'lakukan untuk saya.',
    );
  });

  testWidgets('onboarding tanpa onStartChat tidak menampilkan CTA baru', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const SizedBox.shrink()));
    final context = tester.element(find.byType(Scaffold));
    unawaited(
      maybeShowOnboardingWizard(
        context,
        onboardingDone: false,
        caps: const CapabilitySnapshot(defaultProviderMock: true, groups: []),
        onComplete: () async {},
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lanjut'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lanjut'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('onboarding-first-message')), findsNothing);
  });

  DashboardPage dashboard({bool showStarterCard = false,
      VoidCallback? onChat,
      VoidCallback? onProvider,
      VoidCallback? onHelp,
      VoidCallback? onDismiss}) {
    return DashboardPage(
      status: null,
      caps: null,
      capabilitySnapshot: null,
      doctor: const [],
      events: const [],
      approvals: const [],
      loading: false,
      error: null,
      online: true,
      onRefresh: () async {},
      showStarterCard: showStarterCard,
      onStarterChat: onChat,
      onStarterProvider: onProvider,
      onStarterHelp: onHelp,
      onDismissStarterCard: onDismiss,
    );
  }

  testWidgets('dashboard starter card render dan semua CTA bekerja', (
    tester,
  ) async {
    var chat = false;
    var provider = false;
    var help = false;
    var dismissed = false;
    await tester.pumpWidget(
      wrap(
        dashboard(
          showStarterCard: true,
          onChat: () => chat = true,
          onProvider: () => provider = true,
          onHelp: () => help = true,
          onDismiss: () => dismissed = true,
        ),
      ),
    );
    expect(find.byKey(const Key('starter-card')), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn-starter-chat')));
    await tester.tap(find.byKey(const Key('btn-starter-provider')));
    await tester.tap(find.byKey(const Key('btn-starter-help')));
    await tester.tap(find.byKey(const Key('btn-starter-dismiss')));
    expect(chat, isTrue);
    expect(provider, isTrue);
    expect(help, isTrue);
    expect(dismissed, isTrue);
  });

  testWidgets('dashboard tanpa flag tidak merender starter card (golden-safe)',
      (tester) async {
    await tester.pumpWidget(wrap(dashboard()));
    expect(find.byKey(const Key('starter-card')), findsNothing);
  });

  test('AppSettings: showStarterCard persist dan default advancedMode false',
      () async {
    SharedPreferences.setMockInitialValues({});
    final loaded = await AppSettings.load();
    expect(loaded.advancedMode, isFalse);
    expect(loaded.showStarterCard, isTrue);

    await loaded.copyWith(showStarterCard: false).save();
    final reloaded = await AppSettings.load();
    expect(reloaded.showStarterCard, isFalse);
    expect(reloaded.advancedMode, isFalse);

    await reloaded.copyWith(advancedMode: true).save();
    expect((await AppSettings.load()).advancedMode, isTrue);
  });
}
