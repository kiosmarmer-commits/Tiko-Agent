import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/chat_artifact_panel.dart';
import 'package:agent_flutter/ui/chat_controller.dart';
import 'package:agent_flutter/ui/pages/chat_page.dart';
import 'package:agent_flutter/ui/voice_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ChatController chatWith(Map<String, String> message) {
    final chat = ChatController(
      HttpAgentRepository(
        AgentApiClient(baseUrl: 'http://localhost:8787', token: 'test'),
      ),
      sessionKey: 'flutter:test',
    );
    chat.online = true;
    chat.messages.add(message);
    return chat;
  }

  Future<void> pumpChat(
    WidgetTester tester,
    ChatController chat, {
    VoidCallback? onClose,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('id'),
        home: Scaffold(
          body: ChatPage(
            chat: chat,
            sessionKey: 'flutter:test',
            voice: VoiceService(),
            artifactsListing: const ArtifactsListing(files: []),
            onOpenArtifactFile: (_) {},
            onCloseArtifactFile: onClose ?? () {},
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('panel file membaca referensi dari text pesan', (tester) async {
    final chat = chatWith({
      'role': 'user',
      'text': 'lihat @file:lama.txt',
    });
    addTearDown(chat.dispose);
    await pumpChat(tester, chat);

    await tester.tap(find.byKey(const Key('btn-chat-files')));
    await tester.pump();

    final panel = tester.widget<ChatArtifactPanel>(
      find.byType(ChatArtifactPanel),
    );
    expect(panel.sessionRefs, contains('lama.txt'));
  });

  testWidgets('panel file yang dibuka manual dapat ditutup', (tester) async {
    final chat = chatWith({'role': 'user', 'text': 'halo'});
    addTearDown(chat.dispose);
    var closeCalls = 0;
    await pumpChat(tester, chat, onClose: () => closeCalls++);

    await tester.tap(find.byKey(const Key('btn-chat-files')));
    await tester.pump();
    expect(find.byType(ChatArtifactPanel), findsOneWidget);

    await tester.tap(find.byTooltip('Tutup panel file'));
    await tester.pump();

    expect(closeCalls, 1);
    expect(find.byType(ChatArtifactPanel), findsNothing);
  });
}
