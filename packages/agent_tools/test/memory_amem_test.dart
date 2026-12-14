// Test memory_amem tool (docs/70): state JSON di workspace, aksi
// add/search/related/stats/remove, evolution, validasi argumen.

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

final session = Session(id: 's1', channel: 'test', userKey: 'u1');

void main() {
  late Directory tmp;
  late ToolContext ctx;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('amemtool');
    ctx = ToolContext(session: session, workspacePath: tmp.path);
  });
  tearDown(() async => tmp.delete(recursive: true));

  test('add → catatan tersimpan di .amem/notes.json', () async {
    final tool = MemoryAmemTool();
    final r = await tool.run({
      'action': 'add',
      'content': 'Pelanggan bandung pesan kopi arabika gayo',
      'tags': ['pelanggan'],
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    expect(m['action'], 'added');
    expect(
      File('${tmp.path}/.amem/notes.json').existsSync(),
      isTrue,
    );
    final stored =
        jsonDecode(File('${tmp.path}/.amem/notes.json').readAsStringSync());
    expect((stored['notes'] as List), hasLength(1));
  });

  test('add konten sangat mirip → evolved (bukan duplikat)', () async {
    final tool = MemoryAmemTool();
    await tool.run({
      'action': 'add',
      'content': 'Pelanggan bandung pesan kopi arabika gayo',
    }, ctx);
    final r = await tool.run({
      'action': 'add',
      'content': 'Pelanggan bandung pesan kopi arabika gayo tiap senin',
    }, ctx);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    expect(m['action'], 'evolved');
    expect(m['evolved_from'], isNotNull);
    expect(m['evolution_count'], 1);
    final stored =
        jsonDecode(File('${tmp.path}/.amem/notes.json').readAsStringSync());
    expect(stored['notes'], hasLength(1));
  });

  test('search mengembalikan hasil ber skor; kosong tanpa overlap',
      () async {
    final tool = MemoryAmemTool();
    await tool.run({
      'action': 'add',
      'content': 'Pelanggan bandung pesan kopi arabika gayo',
    }, ctx);
    final r = await tool.run({
      'action': 'search',
      'query': 'pesan kopi bandung',
    }, ctx);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    expect(m['items'], isNotEmpty);
    final empty = await tool.run({
      'action': 'search',
      'query': 'xyzq',
    }, ctx);
    expect((jsonDecode(empty.content) as Map)['items'], isEmpty);
  });

  test('related & stats', () async {
    final tool = MemoryAmemTool();
    final first = await tool.run({
      'action': 'add',
      'content': 'Pelanggan bandung pesan kopi arabika gayo',
    }, ctx);
    final id = '${(jsonDecode(first.content) as Map)['id']}';
    await tool.run({
      'action': 'add',
      'content': 'Kopi arabika gayo dikirim ke bandung tiap senin',
    }, ctx);
    final rel = await tool.run({'action': 'related', 'id': id}, ctx);
    final relMap = jsonDecode(rel.content) as Map<String, dynamic>;
    expect(relMap['items'], isNotEmpty);
    final stats = await tool.run({'action': 'stats'}, ctx);
    final statMap = jsonDecode(stats.content) as Map<String, dynamic>;
    expect(statMap['total_notes'], 2);
    expect((statMap['total_links'] as num), greaterThanOrEqualTo(1));
  });

  test('remove menghapus + id tidak ditemukan → error', () async {
    final tool = MemoryAmemTool();
    final first = await tool.run({
      'action': 'add',
      'content': 'Pelanggan bandung pesan kopi arabika gayo',
    }, ctx);
    final id = '${(jsonDecode(first.content) as Map)['id']}';
    final r = await tool.run({'action': 'remove', 'id': id}, ctx);
    expect(r.isError, isFalse, reason: r.content);
    final missing = await tool.run({'action': 'remove', 'id': id}, ctx);
    expect(missing.isError, isTrue);
  });

  test('content kosong / action tidak dikenal → error jelas', () async {
    final tool = MemoryAmemTool();
    final r1 = await tool.run({'action': 'add', 'content': '   '}, ctx);
    expect(r1.isError, isTrue);
    final r2 = await tool.run({'action': 'explode'}, ctx);
    expect(r2.isError, isTrue);
  });
}
