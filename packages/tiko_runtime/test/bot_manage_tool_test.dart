import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/src/bot_manage_tool.dart';
import 'package:tiko_runtime/src/bot_mode.dart';
import 'package:test/test.dart';

void main() {
  late Directory temp;
  late BotStore store;
  late BotManageTool tool;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('bot_manage_tool_');
    store = BotStore(dataDir: temp.path);
    await store.load();
    tool = BotManageTool(
      store: store,
      hasTool: (name) => const {'web_search', 'calc'}.contains(name),
    );
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  Future<ToolResult> run(Map<String, dynamic> args) => tool.run(args, _ctx());

  test('BOTMANAGE-1: create + list + get', () async {
    final created = await run({
      'action': 'create',
      'id': 'research-bot',
      'name': 'Research Bot',
      'persona': 'Peneliti teliti',
      'tool_allowlist': ['web_search', 'calc'],
    });
    expect(created.isError, isFalse);
    expect(created.content, contains('"id": "research-bot"'));

    final listed = await run({'action': 'list'});
    expect(listed.isError, isFalse);
    expect(listed.content, contains('research-bot'));

    final got = await run({'action': 'get', 'id': 'research-bot'});
    expect(got.isError, isFalse);
    expect(got.content, contains('"name": "Research Bot"'));
  });

  test('BOTMANAGE-2: create dengan allowlist tool tak dikenal ditolak fail-closed', () async {
    final r = await run({
      'action': 'create',
      'id': 'badbot',
      'name': 'Bad',
      'tool_allowlist': ['web_search', 'tool_tidak_ada'],
    });
    expect(r.isError, isTrue);
    expect(r.content, contains('fail-closed'));
    expect(r.content, contains('tool_tidak_ada'));
    expect(store.get('badbot'), isNull);
  });

  test('BOTMANAGE-3: id invalid, name kosong, dan duplikat ditolak', () async {
    final badId = await run({'action': 'create', 'id': 'Bad/Id', 'name': 'x'});
    expect(badId.isError, isTrue);

    final noName = await run({'action': 'create', 'id': 'okid'});
    expect(noName.isError, isTrue);
    expect(noName.content, contains('name wajib'));

    await run({'action': 'create', 'id': 'okid', 'name': 'Pertama'});
    final dup = await run({'action': 'create', 'id': 'okid', 'name': 'Lagi'});
    expect(dup.isError, isTrue);
    expect(dup.content, contains('sudah ada'));
  });

  test('BOTMANAGE-4: update hanya mengubah field yang diberikan', () async {
    await run({
      'action': 'create',
      'id': 'bot-up',
      'name': 'Awal',
      'persona': 'persona awal',
    });
    final updated = await run({
      'action': 'update',
      'id': 'bot-up',
      'name': 'Baru',
    });
    expect(updated.isError, isFalse);
    expect(updated.content, contains('"name": "Baru"'));
    expect(updated.content, contains('persona awal'));

    final missing = await run({'action': 'update', 'id': 'tak-ada', 'name': 'x'});
    expect(missing.isError, isTrue);
    expect(missing.content, contains('tidak ditemukan'));
  });

  test('BOTMANAGE-5: delete menghapus bot dan delete ulang ditolak', () async {
    await run({'action': 'create', 'id': 'bot-del', 'name': 'Dihapus'});
    final del = await run({'action': 'delete', 'id': 'bot-del'});
    expect(del.isError, isFalse);
    expect(store.get('bot-del'), isNull);

    final again = await run({'action': 'delete', 'id': 'bot-del'});
    expect(again.isError, isTrue);
    expect(again.content, contains('tidak ditemukan'));
  });

  test('BOTMANAGE-6: action tidak dikenal dan id kosong fail-closed', () async {
    final unknown = await run({'action': 'reboot'});
    expect(unknown.isError, isTrue);

    final noId = await run({'action': 'get'});
    expect(noId.isError, isTrue);
    expect(noId.content, contains('id wajib'));
  });

  test('BOTMANAGE-8: model provider tidak dikenal ditolak fail-closed', () async {
    final guarded = BotManageTool(
      store: store,
      hasTool: (name) => const {'web_search', 'calc'}.contains(name),
      providerExists: (id) => id == 'p1',
    );
    Future<ToolResult> guardedRun(Map<String, dynamic> args) =>
        guarded.run(args, _ctx());

    final bad = await guardedRun({
      'action': 'create',
      'id': 'bot-model',
      'name': 'Bot Model',
      'model': 'gpt-4o',
    });
    expect(bad.isError, isTrue);
    expect(bad.content, contains('provider tidak dikenal'));
    expect(store.get('bot-model'), isNull);

    await guardedRun({
      'action': 'create',
      'id': 'bot-model',
      'name': 'Bot Model',
      'model': 'p1',
    });
    final badUpdate = await guardedRun({
      'action': 'update',
      'id': 'bot-model',
      'model': 'claude-sonnet-4',
    });
    expect(badUpdate.isError, isTrue);
    expect(badUpdate.content, contains('provider tidak dikenal'));

    final okUpdate = await guardedRun({
      'action': 'update',
      'id': 'bot-model',
      'model': 'p1',
    });
    expect(okUpdate.isError, isFalse);
    expect(store.get('bot-model')!.model, 'p1');
  });

  test('BOTMANAGE-7: create tersimpan ke disk dan bisa dimuat ulang', () async {
    await run({
      'action': 'create',
      'id': 'bot-disk',
      'name': 'Disk',
      'tool_allowlist': ['calc'],
    });
    final reloaded = BotStore(dataDir: temp.path);
    await reloaded.load();
    final profile = reloaded.get('bot-disk');
    expect(profile, isNotNull);
    expect(profile!.toolAllowlist, ['calc']);
  });
}

ToolContext _ctx() => ToolContext(
      session: Session(id: 's-test', channel: 'cli', userKey: 'tester'),
      workspacePath: '/tmp',
    );
