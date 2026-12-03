// Test feed_check (integrasi P0): parser RSS 2.0 + Atom, dedupe state
// FIFO di workspace, first_run, path traversal ditolak, HTTP error
// fail-closed. Deterministik — fetch ter-inject, tanpa jaringan.

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

final session = Session(id: 's1', channel: 'test', userKey: 'u1');
final uri = Uri.parse('https://contoh.test/feed.xml');

const rssBody = '''<?xml version="1.0"?>
<rss version="2.0"><channel>
<title>Berita Uji</title>
<item>
  <title>Item Satu</title>
  <link>https://contoh.test/1</link>
  <guid>id-1</guid>
  <pubDate>Mon, 01 Jan 2026 00:00:00 GMT</pubDate>
  <description><![CDATA[Deskripsi &lt;b&gt;satu&lt;/b&gt;]]></description>
</item>
<item>
  <title>Item Dua</title>
  <link>https://contoh.test/2</link>
  <guid>id-2</guid>
  <pubDate>Tue, 02 Jan 2026 00:00:00 GMT</pubDate>
</item>
</channel></rss>''';

const atomBody = '''<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
<title>Atom Uji</title>
<entry>
  <title>Entri Satu</title>
  <link href="https://contoh.test/a1" rel="alternate"/>
  <id>urn:a1</id>
  <updated>2026-01-01T00:00:00Z</updated>
</entry>
<entry>
  <title>Entri Dua</title>
  <link href="https://contoh.test/a2" rel="alternate"/>
  <id>urn:a2</id>
  <updated>2026-01-02T00:00:00Z</updated>
</entry>
</feed>''';

void main() {
  late Directory tmp;
  late ToolContext ctx;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('feedchk');
    ctx = ToolContext(session: session, workspacePath: tmp.path);
  });
  tearDown(() async => tmp.delete(recursive: true));

  FeedCheckTool toolWith(Future<(int, String)> Function(Uri) fetch) =>
      FeedCheckTool(fetch: fetch);

  test('RSS → item terparse, first_run menandai semua', () async {
    final tool = toolWith((_) async => (200, rssBody));
    final r = await tool.run({'url': uri.toString()}, ctx);
    expect(r.isError, isFalse);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    expect(m['ok'], isTrue);
    expect(m['feed_title'], 'Berita Uji');
    expect(m['first_run'], isTrue);
    expect(m['new_count'], 2);
    final items = m['items'] as List;
    expect(items.first['id'], 'id-1');
    expect(items.first['title'], 'Item Satu');
    expect(items.first['link'], 'https://contoh.test/1');
    expect((m['state_path'] as String), startsWith('.feed_state'));
  });

  test('Atom → entry terparse via link href', () async {
    final tool = toolWith((_) async => (200, atomBody));
    final r = await tool.run({'url': uri.toString()}, ctx);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    expect(m['feed_title'], 'Atom Uji');
    final items = m['items'] as List;
    expect(items.first['id'], 'urn:a1');
    expect(items.first['link'], 'https://contoh.test/a1');
  });

  test('run kedua → dedupe; item baru saja', () async {
    var body = rssBody;
    final tool = toolWith((_) async => (200, body));
    await tool.run({'url': uri.toString()}, ctx);
    body = rssBody.replaceFirst(
      '</channel>',
      '''<item><title>Item Tiga</title><link>https://contoh.test/3</link><guid>id-3</guid></item></channel>''',
    );
    final r = await tool.run({'url': uri.toString()}, ctx);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    expect(m['first_run'], isFalse);
    expect(m['new_count'], 1);
    expect((m['items'] as List).single['id'], 'id-3');
  });

  test('state FIFO cap 200 id (akumulasi lintas run)', () async {
    // Parser di-cap 50 item per fetch — 5 run x 45 id baru = 225 total.
    for (var run = 0; run < 5; run++) {
      final items = List.generate(45, (i) => '<item><title>t$i</title>'
          '<guid>g-$run-$i</guid></item>').join();
      final body = '<rss><channel>$items</channel></rss>';
      final t = toolWith((_) async => (200, body));
      await t.run({'url': uri.toString()}, ctx);
    }
    final stateFile = File(
        '${tmp.path}/.feed_state/${_hash(uri.toString())}.json');
    final seen = (jsonDecode(stateFile.readAsStringSync())
        as Map<String, dynamic>)['seen'] as List;
    expect(seen.length, 200);
    expect(seen.first, 'g-0-25');
    expect(seen.last, 'g-4-44');
  });

  test('state path traversal ditolak', () async {
    final tool = toolWith((_) async => (200, rssBody));
    final r = await tool.run({'url': uri.toString(), 'state': '../evil.json'}, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('di luar workspace'));
  });

  test('non-200 → error fail-closed', () async {
    final tool = toolWith((_) async => (404, 'gone'));
    final r = await tool.run({'url': uri.toString()}, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('404'));
  });

  test('url non-http / kosong ditolak', () async {
    final tool = toolWith((_) async => (200, rssBody));
    final r1 = await tool.run({'url': 'ftp://x/feed'}, ctx);
    final r2 = await tool.run({'url': 'https:///nohost'}, ctx);
    final r3 = await tool.run({'url': ' '}, ctx);
    expect(r1.isError, isTrue);
    expect(r2.isError, isTrue);
    expect(r3.isError, isTrue);
  });
}

String _hash(String s) {
  // replika default: md5 hex dari url (sinkron dengan resolveStatePath).
  final p = resolveStatePath(null, Directory.systemTemp.path, s);
  return p!.split('/').last.replaceAll('.json', '');
}
