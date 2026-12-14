import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;
import 'package:tiko_runtime/src/memory_multihop_tool.dart';
import 'package:test/test.dart';

/// docs/79 — tool `memory_multihop` (wiring F29 EntityGraph): retrieval
/// multi-hop HippoRAG di atas fakta memori, fail-closed, deterministik.
void main() {
  late Directory temp;
  late String graphPath;

  Fact fact(String id, String text, {String state = 'active'}) => Fact(
        id: id,
        text: text,
        state: state,
      );

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('multihop-');
    graphPath = p.join(temp.path, 'memory', 'entity_graph.json');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  MemoryMultiHopTool buildTool(List<Fact> facts) => MemoryMultiHopTool(
        factsProvider: () async => facts,
        graphPath: graphPath,
      );

  Future<Map<String, dynamic>> run(
    MemoryMultiHopTool tool,
    Map<String, dynamic> args,
  ) async {
    final res = await tool.run(args, ToolContext(
      session: Session(id: 's', channel: 'cli', userKey: 'u'),
      workspacePath: temp.path,
    ));
    return jsonDecode(res.content) as Map<String, dynamic>;
  }

  test('multi-hop: query via entitas perantara menemukan fakta target', () async {
    final tool = buildTool([
      fact('f1', 'Alice works at Acme Corp.'),
      fact('f2', 'Acme Corp is headquartered in Paris.'),
      fact('f3', 'The sky is blue and the grass is green.'),
    ]);
    final out = await run(tool, {
      'action': 'search',
      'query': 'Where does Alice work, in which city?',
    });
    expect(out['ok'], isTrue);
    final results = (out['results'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    // F1 & F2 tersambung lewat entitas 'Acme Corp' — keduanya ditemukan
    // walau query tidak berbagi kata dengan teks F2.
    expect(results.map((r) => r['id']), containsAll(['f1', 'f2']));
    expect(results.map((r) => r['id']), isNot(contains('f3')));
  });

  test('fail-closed: query tanpa entitas cocok → hasil kosong', () async {
    final tool = buildTool([
      fact('f1', 'Alice works at Acme Corp.'),
    ]);
    final out = await run(tool, {
      'action': 'search',
      'query': 'apa itu konvolusi?',
    });
    expect(out['ok'], isTrue);
    expect((out['results'] as List), isEmpty);
  });

  test('query kosong ditolak (ArgumentError → error result)', () async {
    final tool = buildTool([]);
    final out = await run(tool, {'action': 'search', 'query': '  '});
    expect(out['ok'], isFalse);
    expect(out['error'], isNotEmpty);
  });

  test('fakta non-aktif tidak pernah dikembalikan', () async {
    final tool = buildTool([
      fact('f1', 'Alice works at Acme Corp.', state: 'rejected'),
      fact('f2', 'Bob works at Globex.'),
    ]);
    final out = await run(tool, {
      'action': 'search',
      'query': 'Alice',
    });
    expect((out['results'] as List), isEmpty);
  });

  test('index idempoten: search berulang tidak menggandakan hasil', () async {
    final facts = [
      fact('f1', 'Alice works at Acme Corp.'),
      fact('f2', 'Acme Corp is headquartered in Paris.'),
    ];
    final tool = buildTool(facts);
    final first = await run(tool, {'action': 'search', 'query': 'Alice'});
    final second = await run(tool, {'action': 'search', 'query': 'Alice'});
    expect(jsonEncode(first), jsonEncode(second));
    final status = await run(tool, {'action': 'status'});
    expect(status['active_facts'], 2);
    expect((status['entities'] as num).toInt(), greaterThan(0));
  });

  test('top_k membatasi jumlah hasil', () async {
    final tool = buildTool([
      for (var i = 0; i < 10; i++)
        fact('f$i', 'Alice works at Acme Corp unit $i.'),
    ]);
    final out = await run(tool, {
      'action': 'search',
      'query': 'Alice Acme',
      'top_k': 2,
    });
    expect((out['results'] as List).length, lessThanOrEqualTo(2));
  });

  test('action tidak dikenal → error jujur', () async {
    final tool = buildTool([]);
    final out = await run(tool, {'action': 'hocus'});
    expect(out['ok'], isFalse);
    expect(out['error'], contains('search|status'));
  });
}
