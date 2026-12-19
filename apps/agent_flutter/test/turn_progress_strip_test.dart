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

ChatController _busyController({
  AgentActivityPhase phase = AgentActivityPhase.processing,
  String? activeTool,
}) {
  final chat = ChatController(HttpAgentRepository(AgentApiClient(
    baseUrl: 'http://localhost:1',
    token: 'test-token',
  )));
  chat.busy = true;
  chat.busySince = DateTime.now();
  chat.activityPhase = phase;
  chat.activeTool = activeTool;
  return chat;
}

void main() {
  test('toolIconFor memetakan kategori tool ke ikon kontekstual', () {
    expect(toolIconFor('read_file'), Icons.description_outlined);
    expect(toolIconFor('write_file'), Icons.edit_note_rounded);
    expect(toolIconFor('patch_file'), Icons.edit_note_rounded);
    expect(toolIconFor('web_search'), Icons.travel_explore_outlined);
    expect(toolIconFor('run_shell'), Icons.terminal_outlined);
    expect(toolIconFor('memory_recall'), Icons.psychology_outlined);
    expect(toolIconFor('mcp_github_list'), Icons.extension_outlined);
    expect(toolIconFor('custom_tool'), Icons.build_outlined);
  });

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
    },
  );

  testWidgets('turn dengan delete_file atau move_copy menampilkan undo', (
    tester,
  ) async {
    final chat = _controllerWithTrace([
      {
        'name': 'delete_file',
        'call_id': 'c-delete',
        'is_error': false,
        'status': 'complete',
        'duration_ms': 5,
        'path': 'obsolete.txt',
      },
      {
        'name': 'move_copy',
        'call_id': 'c-move',
        'is_error': false,
        'status': 'complete',
        'duration_ms': 5,
        'src': 'old.txt',
        'dest': 'new.txt',
      },
    ]);
    await tester.pumpWidget(_wrap(chat, onUndoTurn: () {}));
    await tester.tap(find.byKey(const Key('strip-turn-summary')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('btn-turn-undo')), findsOneWidget);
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

  testWidgets('strip busy menampilkan progres determinate 2/5 dari toolProgress',
      (tester) async {
    final chat = _busyController(phase: AgentActivityPhase.tool, activeTool: 'read_file');
    chat.activeProgressDone = 2;
    chat.activeProgressTotal = 5;
    await tester.pumpWidget(_wrap(chat));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('strip-detail-toggle')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('2/5 langkah'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('strip busy menampilkan satu baris ringkas Bekerja Ns',
      (tester) async {
    final chat = _busyController(phase: AgentActivityPhase.tool, activeTool: 'read_file');
    chat.lastTurnTrace.add({
      'name': 'read_file', 'call_id': 'c1', 'is_error': false, 'status': 'running', 'duration_ms': 0,
    });
    await tester.pumpWidget(_wrap(chat));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Bekerja'), findsOneWidget);
    // Tahan-timing: angka elapsed bisa >0 di runner lambat (jam nyata vs fake clock).
    expect(find.textContaining(RegExp(r'\d+ dtk')), findsOneWidget);
    expect(find.textContaining(RegExp(r'\d+ alat')), findsOneWidget);
    // Detail (chip tool) dilipat — tidak terlihat sebelum toggle.
    expect(find.text('Read File'), findsNothing);
  });

  testWidgets('strip busy menampilkan chip timer elapsed', (tester) async {
    final chat = _busyController();
    await tester.pumpWidget(_wrap(chat));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('dtk'), findsOneWidget);
  });

  testWidgets('strip processing tanpa trace menampilkan indikator berpikir',
      (tester) async {
    final chat = _busyController();
    await tester.pumpWidget(_wrap(chat));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('strip-detail-toggle')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Sedang berpikir…'), findsOneWidget);
  });

  testWidgets('strip busy menampilkan garis langkah dari trace', (tester) async {
    final chat = _busyController(phase: AgentActivityPhase.tool, activeTool: 'read_file');
    chat.lastTurnTrace.addAll([
      {'name': 'read_file', 'call_id': 'c1', 'is_error': false, 'status': 'complete', 'duration_ms': 4},
      {'name': 'web_search', 'call_id': 'c2', 'is_error': false, 'status': 'running', 'duration_ms': 0},
    ]);
    await tester.pumpWidget(_wrap(chat));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('strip-detail-toggle')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('1 file dibaca'), findsOneWidget);
    expect(find.textContaining('1 pencarian web'), findsOneWidget);
  });
}
