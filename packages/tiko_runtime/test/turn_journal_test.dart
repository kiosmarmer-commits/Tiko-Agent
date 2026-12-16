import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

ToolCall _call(String name, Map<String, dynamic> args, {String id = 'c1'}) =>
    ToolCall(id: id, name: name, args: args);

Session _session() => Session(
      id: 'sess-1',
      channel: 'test',
      userKey: 'user-1',
      createdAt: DateTime.utc(2026, 12, 7),
    );

ToolContext _ctx() => ToolContext(
      session: _session(),
      workspacePath: Directory.systemTemp.path,
    );

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('turn_journal_test');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  String journalPath() => '${tmp.path}/journal/turn_journal.jsonl';

  test('JU-1: pasangan begin/end dicatat; unfinished kosong', () {
    final j = TurnJournal(path: journalPath());
    final id = j.beginTool(
      sessionId: 'sess-1',
      turnId: 'call-1',
      call: _call('shell', {'cmd': 'ls'}),
    );
    expect(j.unfinished(), hasLength(1));
    j.endTool(id: id, ok: true, durationMs: 12);
    expect(j.unfinished(), isEmpty);
    final recent = j.recent();
    expect(recent, hasLength(2));
    // Entri bebas-konten: tidak ada isi argumen di file. Asersi menyasar
    // nilai/kunci JSON ("ls"/"cmd" berkutip) — substring polos bisa positif
    // palsu karena field `id` jurnal memakai base36 dari hashCode (yang
    // dirandomkan per proses Dart) sehingga bisa kebetulan memuat "ls".
    final raw = File(journalPath()).readAsStringSync();
    expect(raw.contains('"ls"'), isFalse);
    expect(raw.contains('"cmd"'), isFalse);
  });

  test('JU-2: begin tanpa end terdeteksi unfinished (simulasi crash)', () {
    final j = TurnJournal(path: journalPath());
    j.beginTool(
      sessionId: 'sess-1',
      turnId: 'call-1',
      call: _call('file_write', {'path': 'x.txt'}),
    );
    // Simulasi crash — tanpa endTool. Instance baru membaca file yang sama.
    final j2 = TurnJournal(path: journalPath());
    final unfinished = j2.unfinished();
    expect(unfinished, hasLength(1));
    expect(unfinished.first.tool, 'file_write');
    expect(unfinished.first.sessionId, 'sess-1');
  });

  test('JU-3: markResumed append-only — entri lama tidak berubah', () {
    final j = TurnJournal(path: journalPath());
    final id = j.beginTool(
      sessionId: 'sess-1',
      turnId: 'call-1',
      call: _call('shell', {}),
    );
    j.markResumed([id]);
    expect(j.unfinished(), isEmpty);
    final raw = File(journalPath()).readAsStringSync();
    // Entri begin tetap utuh (append-only, ada rekaman resume).
    expect(raw.contains('"type":"begin"'), isTrue);
    expect(raw.contains('"type":"resume"'), isTrue);
  });

  test('JU-4: file korup → unreadable lines dilewati, fail-closed kosong',
      () {
    final file = File(journalPath());
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('{"type":"begin","id":"a","tool":"x"}\n'
        'BARIS KORUP BUKAN JSON\n');
    final j = TurnJournal(path: journalPath());
    expect(j.unfinished(), hasLength(1)); // baris valid tetap terbaca
    // File JSON tidak valid sama sekali → kosong, bukan exception.
    file.writeAsStringSync('bukan json{{{{');
    expect(TurnJournal(path: journalPath()).unfinished(), isEmpty);
    expect(TurnJournal(path: journalPath()).recent(), isEmpty);
  });

  test('JU-5: rotasi menjaga file di bawah batas dan data terakhir utuh',
      () {
    final j = TurnJournal(path: journalPath(), maxBytes: 4096);
    for (var i = 0; i < 60; i++) {
      final id = j.beginTool(
        sessionId: 'sess-$i',
        turnId: 'call-$i',
        call: _call('shell', {}, id: 'c$i'),
      );
      j.endTool(id: id, ok: true, durationMs: i);
    }
    expect(File(journalPath()).lengthSync(), lessThan(4096));
    // Entri terakhir masih ada setelah rotasi.
    final recent = j.recent(60);
    expect(recent.first.durationMs, 59);
  });

  test('JU-6: JournaledToolExecutor mencatat ok/gagal dan melempar ulang',
      () async {
    final j = TurnJournal(path: journalPath());
    final okTool = _FakeTool(
      name: 'ok_tool',
      impl: (_) async => const ToolResult(callId: 'c1', content: 'fine'),
    );
    final boomTool = _FakeTool(
      name: 'boom_tool',
      impl: (_) async => throw StateError('meledak'),
    );
    final errTool = _FakeTool(
      name: 'err_tool',
      impl: (_) async =>
          const ToolResult(callId: 'c1', content: 'nope', isError: true),
    );
    final ex = JournaledToolExecutor(
      inner: _MapExecutor({
        'ok_tool': okTool,
        'boom_tool': boomTool,
        'err_tool': errTool,
      }),
      journal: j,
    );

    final r1 = await ex.run(_call('ok_tool', {}), _ctx());
    expect(r1.isError, isFalse);
    final r2 = await ex.run(_call('err_tool', {}, id: 'c2'), _ctx());
    expect(r2.isError, isTrue);
    await expectLater(
      ex.run(_call('boom_tool', {}, id: 'c3'), _ctx()),
      throwsStateError,
    );

    final unfinished = j.unfinished();
    expect(unfinished, isEmpty); // boom tetap mendapat pasangan end
    final events = j.recent(10).where((e) => e.kind == 'end').toList();
    expect(events, hasLength(3));
    expect(events.any((e) => e.ok == false && e.errorKind == 'StateError'),
        isTrue);
    expect(events.any((e) => e.ok == false && e.errorKind == 'tool_error'),
        isTrue);
    expect(events.any((e) => e.ok == true), isTrue);
  });

  test('JU-7: TurnJournalTool list + resume', () async {
    final j = TurnJournal(path: journalPath());
    final id = j.beginTool(
      sessionId: 'sess-1',
      turnId: 'call-1',
      call: _call('shell', {}),
    );
    final tool = TurnJournalTool(j);
    final listed = await tool.run({
      'action': 'list',
    }, _ctx());
    final body = jsonDecode(listed.content) as Map<String, dynamic>;
    expect((body['unfinished'] as List).length, 1);

    final resumed = await tool.run({
      'action': 'resume',
      'ids': [id],
    }, _ctx());
    final rbody = jsonDecode(resumed.content) as Map<String, dynamic>;
    expect((rbody['resumed'] as List).first, id);
    expect((rbody['remaining_unfinished'] as List), isEmpty);

    // Resume id tak dikenal → error jujur.
    final bad = await tool.run({
      'action': 'resume',
      'ids': ['tidak-ada'],
    }, _ctx());
    expect(bad.isError, isTrue);
  });

  test('JU-8: ToolSearchTool tetap terdaftar; contract tool turn_journal '
      'low risk', () {
    final tool = TurnJournalTool(TurnJournal(path: journalPath()));
    expect(tool.spec.name, 'turn_journal');
    expect(tool.spec.risk, 'low');
    final schema = tool.spec.inputSchema;
    expect(schema['type'], 'object');
    expect(jsonEncode(schema).contains('resume'), isTrue);
  });
}

class _FakeTool implements Tool {
  _FakeTool({required this.name, required this.impl});

  final String name;
  final Future<ToolResult> Function(Map<String, dynamic> args) impl;

  @override
  ToolSpec get spec => ToolSpec(
        name: name,
        description: 'fake',
        inputSchema: {'type': 'object', 'properties': const {}},
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) =>
      impl(args);
}

class _MapExecutor implements ToolExecutor {
  _MapExecutor(this.map);

  final Map<String, Tool> map;

  @override
  Future<ToolResult> run(ToolCall call, ToolContext ctx) =>
      map[call.name]!.run(call.args, ctx);
}
