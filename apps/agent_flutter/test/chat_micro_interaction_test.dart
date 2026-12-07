import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/chat_controller.dart';
import 'package:agent_flutter/ui/pages/chat_page.dart';
import 'package:agent_flutter/ui/voice_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Micro-interaction chat: indikator mengetik saat jawaban asisten masih
/// placeholder (`pending`), transisi halus, dan perilaku reduce motion.
void main() {
  ChatController chatWith(Map<String, String> message) {
    final chat = ChatController(
      HttpAgentRepository(
        AgentApiClient(baseUrl: 'http://localhost:8787', token: 'test'),
      ),
      sessionKey: 'flutter:test',
    );
    chat.messages.add(message);
    return chat;
  }

  Future<void> pumpChat(
    WidgetTester tester,
    ChatController chat, {
    bool disableAnimations = false,
  }) async {
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('id'),
          home: Scaffold(
            body: ChatPage(
              chat: chat,
              sessionKey: 'flutter:test',
              voice: VoiceService(),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

  }

  testWidgets('jawaban asisten placeholder menampilkan indikator mengetik', (
    tester,
  ) async {
    await pumpChat(
      tester,
      chatWith({'role': 'assistant', 'text': '…', 'pending': '1'}),
    );

    expect(find.byKey(const Key('chat-typing-indicator')), findsOneWidget);
    expect(find.text('…'), findsNothing);
  });

  testWidgets('pesan selesai: indikator mengetik hilang, teks tampil', (
    tester,
  ) async {
    await pumpChat(
      tester,
      chatWith({
        'role': 'assistant',
        'text': 'Jawaban final agen.',
        'ts': '2026-12-20T08:00:00Z',
      }),
    );

    expect(find.byKey(const Key('chat-typing-indicator')), findsNothing);
    expect(find.text('Jawaban final agen.'), findsOneWidget);
  });

  testWidgets('reduce motion: indikator tetap tampil sebagai titik statis', (
    tester,
  ) async {
    await pumpChat(
      tester,
      chatWith({'role': 'assistant', 'text': '…', 'pending': '1'}),
      disableAnimations: true,
    );

    expect(find.byKey(const Key('chat-typing-indicator')), findsOneWidget);
  });

  testWidgets('pesan user juga mendapat entrance animation (fade)', (
    tester,
  ) async {
    await pumpChat(
      tester,
      chatWith({'role': 'user', 'text': 'halo agen'}),
    );

    expect(find.text('halo agen'), findsOneWidget);
    expect(find.byType(FadeTransition), findsWidgets);
  });
}
