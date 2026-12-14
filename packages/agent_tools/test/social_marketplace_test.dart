// Test social_marketplace_listing (docs/69): gerbang dua lapis
// fail-closed (marketplace_browser + marketplace_ack_tos), draft
// terstruktur bila keduanya on, checklist otomatisasi manual.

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
    tmp = await Directory.systemTemp.createTemp('socialmkt');
    ctx = ToolContext(session: session, workspacePath: tmp.path);
  });
  tearDown(() async => tmp.delete(recursive: true));

  test('tanpa gate → fail-closed dengan penjelasan ToS', () async {
    final tool = const SocialMarketplaceListingTool(
      gate: SocialMarketplaceGate(),
    );
    final r = await tool.run({'title': 'Kaos', 'price': 99}, ctx);
    expect(r.isError, isTrue);
    expect(r.content, contains('tidak punya API resmi'));
  });

  test('hanya satu flag on → tetap fail-closed', () async {
    final tool = const SocialMarketplaceListingTool(
      gate: SocialMarketplaceGate(
        browserEnabled: true,
        tosAcknowledged: false,
      ),
    );
    final r = await tool.run({'title': 'Kaos', 'price': 99}, ctx);
    expect(r.isError, isTrue);
  });

  test('kedua flag on → draft listing + checklist, tanpa eksekusi',
      () async {
    final tool = const SocialMarketplaceListingTool(
      gate: SocialMarketplaceGate(
        browserEnabled: true,
        tosAcknowledged: true,
      ),
    );
    final r = await tool.run({
      'title': 'Kaos Polos Premium',
      'price': 149000,
      'currency': 'IDR',
      'condition': 'new',
      'image_urls': ['https://cdn.example.com/kaos.jpg'],
    }, ctx);
    expect(r.isError, isFalse, reason: r.content);
    final m = jsonDecode(r.content) as Map<String, dynamic>;
    final listing = m['listing'] as Map<String, dynamic>;
    expect(listing['title'], 'Kaos Polos Premium');
    expect((listing['price'] as Map)['currency'], 'IDR');
    expect((m['automation_checklist'] as List), isNotEmpty);
    expect(m['disclaimer'], contains('ToS'));
  });

  test('title/price tidak valid → error', () async {
    final tool = const SocialMarketplaceListingTool(
      gate: SocialMarketplaceGate(
        browserEnabled: true,
        tosAcknowledged: true,
      ),
    );
    final r = await tool.run({'title': '', 'price': 'bukan-angka'}, ctx);
    expect(r.isError, isTrue);
  });
}
