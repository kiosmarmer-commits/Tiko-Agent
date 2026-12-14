// Test content_calendar (docs/69): add/list/due/mark/remove dengan clock
// injectable — deterministik; store JSON di workspace; validasi ISO8601;
// batas entri; id tidak ditemukan.

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

final session = Session(id: 's1', channel: 'test', userKey: 'u1');

DateTime _fixedClock() => DateTime.utc(2026, 12, 15, 9);

ContentCalendarTool _tool() => ContentCalendarTool(clock: _fixedClock);

void main() {
  late Directory tmp;
  late ToolContext ctx;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('socialcal');
    ctx = ToolContext(session: session, workspacePath: tmp.path);
  });
  tearDown(() async => tmp.delete(recursive: true));

  test('add → entri berstatus scheduled, tersimpan di workspace',
      () async {
    final r = await _tool().run({
      'action': 'add',
      'platform': 'instagram',
      'text': 'katalog baru',
      'scheduled_at': '2026-12-15T08:00:00Z',
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    expect(m['ok'], isTrue);
    expect(File('${tmp.path}/.social_calendar/calendar.json').existsSync(),
        isTrue);
  });

  test('scheduled_at tidak valid → error', () async {
    final r = await _tool().run({
      'action': 'add',
      'platform': 'instagram',
      'text': 'x',
      'scheduled_at': 'besok-pagi',
    }, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('ISO8601'));
  });

  test('due: hanya item scheduled yang waktunya lewat, terurut',
      () async {
    final tool = _tool();
    await tool.run({
      'action': 'add',
      'platform': 'x',
      'text': 'a',
      'scheduled_at': '2026-12-15T07:00:00Z',
    }, ctx);
    await tool.run({
      'action': 'add',
      'platform': 'instagram',
      'text': 'b',
      'scheduled_at': '2026-12-15T06:00:00Z',
    }, ctx);
    await tool.run({
      'action': 'add',
      'platform': 'tiktok',
      'text': 'c',
      'scheduled_at': '2026-12-15T20:00:00Z',
    }, ctx);
    final r = await tool.run({'action': 'due'}, ctx);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    final items = (m['items'] as List).cast<Map>();
    expect(items.length, 2);
    expect(items.first['text'], 'b');
    expect(items.last['text'], 'a');
  });

  test('due tidak mengembalikan item posted', () async {
    final tool = _tool();
    final added = await tool.run({
      'action': 'add',
      'platform': 'x',
      'text': 'a',
      'scheduled_at': '2026-12-15T07:00:00Z',
    }, ctx);
    final id =
        '${(jsonDecode(added.content) as Map)['added']}';
    await tool.run({'action': 'mark', 'id': id, 'status': 'posted'}, ctx);
    final r = await tool.run({'action': 'due'}, ctx);
    expect((jsonDecode(r.content) as Map)['items'], isEmpty);
  });

  test('mark status tidak dikenal → error; id tidak ada → error',
      () async {
    final tool = _tool();
    final r1 = await tool.run({
      'action': 'mark',
      'id': 'x',
      'status': 'melayang',
    }, ctx);
    expect(r1.isError, isTrue);
    final r2 = await tool.run({
      'action': 'mark',
      'id': 'post-tidak-ada',
      'status': 'posted',
    }, ctx);
    expect(r2.isError, isTrue);
  });

  test('mark menyimpan post_id/url; remove menghapus', () async {
    final tool = _tool();
    final added = await tool.run({
      'action': 'add',
      'platform': 'x',
      'text': 'a',
      'scheduled_at': '2026-12-15T07:00:00Z',
    }, ctx);
    final id = '${(jsonDecode(added.content) as Map)['added']}';
    final marked = await tool.run({
      'action': 'mark',
      'id': id,
      'status': 'posted',
      'post_id': 'tw-9',
      'url': 'https://x.com/u/status/9',
    }, ctx);
    expect(marked.isError, isFalse, reason: marked.content);
    final listed = await tool.run({'action': 'list'}, ctx);
    final items =
        ((jsonDecode(listed.content) as Map)['items'] as List).cast<Map>();
    expect(items.single['post_id'], 'tw-9');
    final removed = await tool.run({'action': 'remove', 'id': id}, ctx);
    expect(removed.isError, isFalse);
    final listed2 = await tool.run({'action': 'list'}, ctx);
    expect((jsonDecode(listed2.content) as Map)['items'], isEmpty);
  });
}
