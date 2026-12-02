import 'package:agent_flutter/agent_api_client.dart';
import 'package:agent_flutter/data/agent_repository.dart';
import 'package:agent_flutter/l10n/generated/app_localizations.dart';
import 'package:agent_flutter/ui/chat_controller.dart';
import 'package:agent_flutter/ui/turn_progress_strip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ChatController _controllerWithTrace(List<Map<String, dynamic>> trace) {
  final chat = ChatController(HttpAgentRepository(AgentApiClient(
    baseUrl: 'http://localhost:1',
    token: 'test-token',
  )));
  chat.busy = false;
  chat.lastTurnTrace.addAll(trace);
  return chat;
}

Widget _wrap(ChatController chat, {VoidCallback? onUndoTurn}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('id'),
    home: Scaffold(
      body: TurnProgressStrip(chat: chat, onUndoTurn: onUndoTurn),
    ),
  );
}

void main() {
  testWidgets('turn dengan write_file menampilkan tombol undo yang memanggil callback',
      (tester) async {
    var undone = false;
    final chat = _controllerWithTrace([
      {
        'name': 'write_file',
        'call_id': 'c1',
        'is_error': false,
        'status': 'complete',
        'duration_ms': 12,
        'path': '/tmp/x.txt',
      },
    ]);
    await tester.pumpWidget(_wrap(chat, onUndoTurn: () => undone = true));

    await tester.tap(find.byKey(const Key('strip-turn-summary')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('btn-turn-undo')), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn-turn-undo')));
    expect(undone, isTrue);
  });

  testWidgets('turn tanpa tool mutasi file tidak menampilkan tombol undo',
      (tester) async {
    final chat = _controllerWithTrace([
      {
        'name': 'web_search',
        'call_id': 'c2',
        'is_error': false,
        'status': 'complete',
        'duration_ms': 30,
      },
    ]);
    await tester.pumpWidget(_wrap(chat, onUndoTurn: () {}));

    await tester.tap(find.byKey(const Key('strip-turn-summary')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('btn-turn-undo')), findsNothing);
  });

  testWidgets('path file tool tampil di baris detail expansion', (tester) async {
    final chat = _controllerWithTrace([
      {
        'name': 'patch_file',
        'call_id': 'c3',
        'is_error': false,
        'status': 'complete',
        'duration_ms': 5,
        'path': 'lib/main.dart',
      },
    ]);
    await tester.pumpWidget(_wrap(chat, onUndoTurn: () {}));

    await tester.tap(find.byKey(const Key('strip-turn-summary')));
    await tester.pumpAndSettle();

    expect(find.text('lib/main.dart'), findsOneWidget);
  });

  testWidgets('onUndoTurn null menyembunyikan tombol undo meski ada write_file',
      (tester) async {
    final chat = _controllerWithTrace([
      {
        'name': 'write_file',
        'call_id': 'c4',
        'is_error': false,
        'status': 'complete',
        'duration_ms': 8,
      },
    ]);
    await tester.pumpWidget(_wrap(chat));

    await tester.tap(find.byKey(const Key('strip-turn-summary')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('btn-turn-undo')), findsNothing);
  });
}
