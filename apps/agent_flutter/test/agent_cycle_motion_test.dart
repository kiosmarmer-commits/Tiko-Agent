import 'dart:async';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/approval_card.dart';
import 'package:agent_flutter/ui/chat_controller.dart';
import 'package:agent_flutter/ui/status_icon_transition.dart';
import 'package:agent_flutter/ui/turn_progress_strip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeClient extends AgentApiClient {
  _FakeClient() : super(baseUrl: 'http://127.0.0.1:1', token: 'test');

  late Stream<Map<String, dynamic>> Function(String text) handler;

  @override
  Stream<Map<String, dynamic>> streamChat(
    String text, {
    String sessionKey = 'flutter:default',
    List<ChatAttachmentPayload> attachments = const [],
  }) =>
      handler(text);
}

Widget _wrapL10n(Widget child, {bool disableAnimations = false}) =>
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('id'),
      home: disableAnimations
          ? MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Scaffold(body: child),
            )
          : Scaffold(body: child),
    );

void main() {
  group('UI-UX docs/109: animasi siklus kerja agent', () {
    testWidgets('kartu approval: entrance + shield, tombol berfungsi',
        (tester) async {
      var allowed = false;
      await tester.pumpWidget(_wrapL10n(ApprovalCard(
        confirm: ConfirmRequest(
          id: 'a1',
          prompt: 'Izinkan shell?',
          tool: 'shell',
          risk: 'high',
          args: '{"cmd": "ls"}',
        ),
        onAllow: () => allowed = true,
        onDeny: () {},
      )));

      // Di tengah entrance (200 ms): konten sudah ada di tree.
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('shell'), findsOneWidget);
      expect(find.byKey(const Key('btn-approval-allow')), findsOneWidget);
      // Pump lewat akhir entrance. Jangan pumpAndSettle: denyut shield
      // repeat tak berujung (by design), pumpAndSettle akan timeout.
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byIcon(Icons.shield_outlined), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn-approval-allow')));
      expect(allowed, isTrue);
    });

    testWidgets('kartu approval reduce motion: langsung tampil tanpa transisi',
        (tester) async {
      await tester.pumpWidget(_wrapL10n(
        ApprovalCard(
          confirm: ConfirmRequest(
              id: 'a2', prompt: 'Izinkan?', tool: 'file_read'),
          onAllow: () {},
          onDeny: () {},
        ),
        disableAnimations: true,
      ));
      await tester.pump();
      expect(find.text('file_read'), findsOneWidget);
    });

    testWidgets('strip: detik per-tool tampil saat tool berjalan',
        (tester) async {
      final client = _FakeClient();
      final gate = StreamController<Map<String, dynamic>>();
      client.handler = (_) => gate.stream;
      final chat = ChatController(HttpAgentRepository(client));

      final sending = chat.send('tugas panjang');
      await tester.pump();
      gate.add({'type': 'chat.status', 'state': 'running'});
      gate.add({'type': 'chat.toolStart', 'name': 'shell', 'call_id': 'c1'});
      await tester.pump();
      expect(chat.activityPhase, AgentActivityPhase.tool);
      expect(chat.activeToolSince, isNotNull);

      await tester.pumpWidget(
          _wrapL10n(TurnProgressStrip(chat: chat)));
      await tester.pump(const Duration(seconds: 1, milliseconds: 100));
      expect(find.byKey(const Key('strip-tool-elapsed')), findsOneWidget);

      gate.add({'type': 'done'});
      await gate.close();
      await sending;
      await tester.pump();
    });

    testWidgets('strip: hint masih-berjalan untuk tool lama (>10 dtk)',
        (tester) async {
      final client = _FakeClient();
      final gate = StreamController<Map<String, dynamic>>();
      client.handler = (_) => gate.stream;
      final chat = ChatController(HttpAgentRepository(client));

      final sending = chat.send('perintah lambat');
      await tester.pump();
      gate.add({'type': 'chat.status', 'state': 'running'});
      gate.add({'type': 'chat.toolStart', 'name': 'shell', 'call_id': 'c2'});
      await tester.pump();
      // Geser waktu mulai tool mundur 15 detik (tanpa menunggu nyata).
      chat.debugAdjustToolSinceForTest(
          chat.activeToolSince!.subtract(const Duration(seconds: 15)));

      await tester.pumpWidget(_wrapL10n(
        TurnProgressStrip(chat: chat, onUndoTurn: null),
      ));
      await tester.pump(const Duration(milliseconds: 1100));
      final toggle = find.byKey(const Key('strip-detail-toggle'));
      await tester.tap(toggle);
      await tester.pump();
      expect(find.text('masih berjalan — cek lagi sesaat'), findsOneWidget);

      gate.add({'type': 'done'});
      await gate.close();
      await sending;
      await tester.pump();
    });

    testWidgets('StatusIconTransition: berganti ikon saat status berubah',
        (tester) async {
      Widget host(String status) => MaterialApp(
            home: Scaffold(
              body: StatusIconTransition(
                statusKey: status,
                icon: status == 'running'
                    ? Icons.autorenew
                    : Icons.check_circle_outline,
                color: Colors.green,
              ),
            ),
          );
      await tester.pumpWidget(host('running'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.autorenew), findsOneWidget);
      await tester.pumpWidget(host('done'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.autorenew), findsNothing);
    });
  });
}
