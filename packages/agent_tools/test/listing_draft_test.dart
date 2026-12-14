// Test listing_draft (docs/73 jalur B): paket listing per platform,
// clamp batas karakter, hashtag, deep link, persistensi, validasi, id
// unik dengan clock tersuntik tetap.

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

final session = Session(id: 's1', channel: 'test', userKey: 'u1');

void main() {
  late Directory tmp;
  late ToolContext ctx;
  var fixed = DateTime.utc(2026, 12, 15, 4);

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('listdraft');
    ctx = ToolContext(session: session, workspacePath: tmp.path);
  });
  tearDown(() async => tmp.delete(recursive: true));

  ListingDraftTool tool() => ListingDraftTool(clock: () => fixed);

  test('create semua platform: judul, batas karakter, hashtag, deep link',
      () async {
    final r = await tool().run({
      'action': 'create',
      'name': 'Kopi Arabika Gayo Premium',
      'price': 149000,
      'currency': 'IDR',
      'description': 'Roasting mingguan\n- 250 gram\n- note cokelat',
      'category': 'kopi',
      'condition': 'baru',
      'location': 'Jakarta Selatan',
      'tags': ['Kopi Gayo', 'Arabika'],
      'photos': ['foto/cover.jpg', 'foto/2.jpg'],
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    final packages = (m['packages'] as List).cast<Map<String, dynamic>>();
    expect(m['total_platforms'], 9);
    expect(packages, hasLength(9));

    final byPlatform = {
      for (final p in packages) p['platform'] as String: p,
    };
    final fb = byPlatform['facebook_marketplace']!;
    expect(fb['title'], 'Kopi Arabika Gayo Premium — Baru');
    expect((fb['hashtags'] as List), isEmpty);
    expect(fb['deep_link'], 'https://www.facebook.com/marketplace/create');
    expect(fb['price_display'], 'IDR 149000');
    expect((fb['body'] as String), contains('IDR 149000'));
    expect((fb['body'] as String), contains('- 250 gram'));

    final x = byPlatform['x']!;
    expect((x['title'] as String), isEmpty);
    expect(x['deep_link'],
        startsWith('https://x.com/intent/post?text='));
    final ig = byPlatform['instagram']!;
    expect((ig['hashtags'] as List), contains('#kopigayo'));
    expect((ig['hashtags'] as List), contains('#arabika'));
    expect((ig['hashtags'] as List).length, lessThanOrEqualTo(10));
    expect(ig['manual_step'], isNotEmpty);

    for (final p in packages) {
      final spec = p['platform'] as String;
      final body = p['body'] as String;
      if (spec == 'pinterest') expect(body.length, lessThanOrEqualTo(500));
      if (spec == 'x') expect(body.length, lessThanOrEqualTo(280));
      final title = p['title'] as String;
      if (title.isNotEmpty) expect(title.length, lessThanOrEqualTo(100));
    }

    final stored =
        jsonDecode(File('${tmp.path}/.listing_draft/drafts.json')
                .readAsStringSync()) as Map<String, dynamic>;
    expect((stored['drafts'] as List), hasLength(1));
  });

  test('create subset platform + harga desimal', () async {
    final r = await tool().run({
      'action': 'create',
      'name': 'Keramik Vas',
      'price': 99.5,
      'platforms': ['pinterest', 'x'],
    }, ctx);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    final packages = (m['packages'] as List).cast<Map<String, dynamic>>();
    expect(packages.map((p) => p['platform']),
        ['pinterest', 'x']);
    expect((packages[0]['price_display'] as String), 'IDR 99.50');
  });

  test('create validasi: name kosong, price negatif, platform, condition',
      () async {
    final t = tool();
    final noName = await t.run({'action': 'create', 'price': 1}, ctx);
    expect(noName.isError, isTrue);
    expect(noName.content, contains('name wajib'));

    final negPrice = await t.run(
        {'action': 'create', 'name': 'a', 'price': -1}, ctx);
    expect(negPrice.isError, isTrue);
    expect(negPrice.content, contains('price'));

    final badPlatform = await t.run({
      'action': 'create',
      'name': 'a',
      'price': 1,
      'platforms': ['myspace'],
    }, ctx);
    expect(badPlatform.isError, isTrue);
    expect(badPlatform.content, contains('platform tidak dikenal'));

    final badCondition = await t.run({
      'action': 'create',
      'name': 'a',
      'price': 1,
      'condition': 'antik',
    }, ctx);
    expect(badCondition.isError, isTrue);
    expect(badCondition.content, contains('condition'));
  });

  test('list + show + mark + remove: state persist antar instance', () async {
    final first = await tool().run({
      'action': 'create',
      'name': 'Produk A',
      'price': 10000,
      'platforms': ['x'],
    }, ctx);
    final id =
        '${(jsonDecode(first.content) as Map)['id']}';
    fixed = fixed.add(const Duration(hours: 1));

    final listed = await tool().run({'action': 'list'}, ctx);
    final lm = jsonDecode(listed.content) as Map<String, dynamic>;
    expect(lm['total'], 1);
    expect(((lm['items'] as List).first as Map)['id'], id);

    final shown = await tool().run({'action': 'show', 'id': id}, ctx);
    final sm = jsonDecode(shown.content) as Map<String, dynamic>;
    expect(((sm['draft'] as Map)['packages'] as List), hasLength(1));

    final marked = await tool().run({
      'action': 'mark',
      'id': id,
      'status': 'posted',
    }, ctx);
    expect(marked.isError, isFalse, reason: marked.content);
    final after = await tool().run({'action': 'list'}, ctx);
    final am = jsonDecode(after.content) as Map<String, dynamic>;
    expect(((am['items'] as List).first as Map)['status'], 'posted');

    final badStatus = await tool().run({
      'action': 'mark',
      'id': id,
      'status': 'hmm',
    }, ctx);
    expect(badStatus.isError, isTrue);

    final removed = await tool().run({'action': 'remove', 'id': id}, ctx);
    expect(removed.isError, isFalse, reason: removed.content);
    final gone = await tool().run({'action': 'remove', 'id': id}, ctx);
    expect(gone.isError, isTrue);
    expect(gone.content, contains('tidak ditemukan'));
  });

  test('deep_link action: x memakai intent, platform lain form kosong',
      () async {
    final r = await tool().run({
      'action': 'deep_link',
      'platform': 'x',
      'name': 'Promo Kopi Gayo 250gr',
    }, ctx);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    expect(m['deep_link'],
        'https://x.com/intent/post?text=Promo%20Kopi%20Gayo%20250gr');

    final fb = await tool().run({
      'action': 'deep_link',
      'platform': 'facebook_marketplace',
    }, ctx);
    final fm = jsonDecode(fb.content) as Map<String, dynamic>;
    expect(fm['deep_link'],
        'https://www.facebook.com/marketplace/create');

    final bad = await tool().run({
      'action': 'deep_link',
      'platform': 'myspace',
    }, ctx);
    expect(bad.isError, isTrue);
  });

  test('id unik walau clock tersuntik tetap (dua create)', () async {
    final r1 = await tool().run({
      'action': 'create',
      'name': 'Produk 1',
      'price': 1,
      'platforms': ['x'],
    }, ctx);
    final r2 = await tool().run({
      'action': 'create',
      'name': 'Produk 2',
      'price': 2,
      'platforms': ['x'],
    }, ctx);
    final id1 = '${(jsonDecode(r1.content) as Map)['id']}';
    final id2 = '${(jsonDecode(r2.content) as Map)['id']}';
    expect(id1, isNot(id2));
    final listed = await tool().run({'action': 'list'}, ctx);
    final lm = jsonDecode(listed.content) as Map<String, dynamic>;
    expect(lm['total'], 2);
  });

  test('judul ter-klamp bila nama sangat panjang (batas 100)', () async {
    final r = await tool().run({
      'action': 'create',
      'name': 'K' * 250,
      'price': 1,
      'platforms': ['facebook_marketplace'],
    }, ctx);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    final pkg = (m['packages'] as List).first as Map<String, dynamic>;
    expect((pkg['title'] as String).length, lessThanOrEqualTo(100));
  });
}
