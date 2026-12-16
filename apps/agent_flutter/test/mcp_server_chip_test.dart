import 'dart:async';

import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/chat_controller.dart';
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

Widget _wrapL10n(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('id'),
      home: Scaffold(body: child),
    );

void main() {
  group('UI-UX docs/110: chip server MCP', () {
    testWidgets('tool MCP aktif: chip tampil dengan id server dari nama tool',
        (tester) async {
      final client = _FakeClient();
      final gate = StreamController<Map<String, dynamic>>();
      client.handler = (_) => gate.stream;
      final chat = ChatController(HttpAgentRepository(client));

      final sending = chat.send('buat issue');
      await tester.pump();
      gate.add({'type': 'chat.status', 'state': 'running'});
      gate.add({
        'type': 'chat.toolStart',
        'name': 'mcp_github_create_issue',
        'call_id': 'c1',
      });
      await tester.pump();

      expect(chat.activeTool, 'mcp_github_create_issue');
      expect(chat.activeMcpServer, 'github');

      await tester.pumpWidget(_wrapL10n(TurnProgressStrip(chat: chat)));
      await tester.pump();
      expect(find.byKey(const Key('strip-mcp-server-github')), findsOneWidget);
      expect(find.text('server MCP github'), findsOneWidget);

      gate.add({'type': 'done'});
      await gate.close();
      await sending;
      await tester.pump();
    });

    testWidgets('tool non-MCP: chip server tidak tampil (fail-open)',
        (tester) async {
      final client = _FakeClient();
      final gate = StreamController<Map<String, dynamic>>();
      client.handler = (_) => gate.stream;
      final chat = ChatController(HttpAgentRepository(client));

      final sending = chat.send('baca file');
      await tester.pump();
      gate.add({'type': 'chat.status', 'state': 'running'});
      gate.add({'type': 'chat.toolStart', 'name': 'read_file', 'call_id': 'c2'});
      await tester.pump();

      expect(chat.activeMcpServer, isNull);
      await tester.pumpWidget(_wrapL10n(TurnProgressStrip(chat: chat)));
      await tester.pump();
      expect(find.byKey(const Key('strip-mcp-server-none')), findsOneWidget);
      expect(find.textContaining('server MCP'), findsNothing);

      gate.add({'type': 'done'});
      await gate.close();
      await sending;
      await tester.pump();
    });

    testWidgets(
        'nama MCP tanpa suffix underscore: tidak dianggap server (fail-open)',
        (tester) async {
      expect(mcpServerIdFromToolName('mcp_connect'), isNull);
      expect(mcpServerIdFromToolName('mcp_'), isNull);
      expect(mcpServerIdFromToolName('read_file'), isNull);
      expect(mcpServerIdFromToolName('mcp_github_create_issue'), 'github');
    });

    testWidgets('ringkasan turn: sublabel server dengan dot sukses/error',
        (tester) async {
      final client = _FakeClient();
      final gate = StreamController<Map<String, dynamic>>();
      client.handler = (_) => gate.stream;
      final chat = ChatController(HttpAgentRepository(client));

      final sending = chat.send('dua tool mcp');
      await tester.pump();
      gate.add({'type': 'chat.status', 'state': 'running'});
      gate.add({
        'type': 'chat.toolStart',
        'name': 'mcp_github_list_issues',
        'call_id': 'c3',
      });
      gate.add({
        'type': 'chat.tool',
        'name': 'mcp_github_list_issues',
        'call_id': 'c3',
        'is_error': false,
        'duration_ms': 120,
      });
      gate.add({
        'type': 'chat.toolStart',
        'name': 'mcp_github_create_issue',
        'call_id': 'c4',
      });
      gate.add({
        'type': 'chat.tool',
        'name': 'mcp_github_create_issue',
        'call_id': 'c4',
        'is_error': true,
        'duration_ms': 40,
      });
      gate.add({'type': 'done'});
      await gate.close();
      await sending;
      await tester.pump();

      await tester.pumpWidget(_wrapL10n(TurnProgressStrip(chat: chat)));
      await tester.pump();
      // Ringkasan turn collapsible — buka dulu.
      await tester.tap(find.byKey(const Key('strip-turn-summary')));
      await tester.pumpAndSettle();
      expect(find.text('server MCP github'), findsNWidgets(2));
    });
  });
}
