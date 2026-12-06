import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/src/tool_search.dart';
import 'package:test/test.dart';

ToolSpec _spec(String name, String description) => ToolSpec(
      name: name,
      description: description,
      inputSchema: {'type': 'object', 'properties': const {}},
    );

/// Embedder deterministik 3-dimensi: satu dimensi per kata kunci topik.
/// `tool_a` → (1,0,0), `tool_b` → (0,1,0), `tool_c` → (0,0,1); query
/// mengembalikan vektor sesuai token topik yang muncul di teksnya.
Future<List<double>> Function(String) topicEmbedder() => (text) async {
      final t = text.toLowerCase();
      return [
        t.contains('alpha') ? 1.0 : 0.0,
        t.contains('beta') ? 1.0 : 0.0,
        t.contains('gamma') ? 1.0 : 0.0,
      ];
    };

void main() {
  final specs = [
    _spec('alpha_tool', 'Tool untuk topik alpha: pengolahan data alpha.'),
    _spec('beta_tool', 'Tool untuk topik beta: laporan beta harian.'),
    _spec('gamma_tool', 'Tool untuk topik gamma: kalkulasi gamma.'),
  ];

  test('TR-1: hybrid mempromosikan tool dengan vektor paling mirip', () async {
    final tool = ToolSearchTool(() => specs, embedder: topicEmbedder());
    final res = await tool.run({'query': 'topik alpha', 'k': 3}, _ctx());
    final payload =
        jsonDecode(res.content) as List<dynamic>;
    expect(payload.first['name'], 'alpha_tool');
  });

  test('TR-2: query beta → beta_tool pertama (RRF stabil dua query)', () async {
    final tool = ToolSearchTool(() => specs, embedder: topicEmbedder());
    final res = await tool.run({'query': 'laporan beta'}, _ctx());
    final payload = jsonDecode(res.content) as List<dynamic>;
    expect(payload.first['name'], 'beta_tool');
  });

  test('TR-3: embedder melempar → fail-closed lexical, tidak pernah error',
      () async {
    final tool = ToolSearchTool(
      () => specs,
      embedder: (_) async => throw StateError('provider down'),
    );
    final res = await tool.run({'query': 'topik alpha'}, _ctx());
    expect(res.isError, isFalse);
    final payload = jsonDecode(res.content) as List<dynamic>;
    expect(payload.map((e) => e['name']), contains('alpha_tool'));
  });

  test('TR-4: embedder null → perilaku lexical identik rankToolSpecs',
      () async {
    final tool = ToolSearchTool(() => specs);
    final res = await tool.run({'query': 'alpha'}, _ctx());
    final expected = rankToolSpecs(specs, 'alpha', k: 8);
    final payload = jsonDecode(res.content) as List<dynamic>;
    expect([for (final p in payload) p['name']], expected.map((s) => s.name));
  });

  test('TR-5: embedding kosong → fallback lexical', () async {
    final tool = ToolSearchTool(() => specs, embedder: (_) async => []);
    final res = await tool.run({'query': 'alpha'}, _ctx());
    expect(res.isError, isFalse);
    expect((jsonDecode(res.content) as List).map((e) => e['name']),
        contains('alpha_tool'));
  });

  test('TR-6: hybrid deterministik — dua pemanggilan hasil sama', () async {
    final tool = ToolSearchTool(() => specs, embedder: topicEmbedder());
    final a = await tool.run({'query': 'gamma'}, _ctx());
    final b = await tool.run({'query': 'gamma'}, _ctx());
    expect(a.content, b.content);
  });
}

ToolContext _ctx() => ToolContext(
      session: Session(
        id: 's',
        channel: 'test',
        userKey: 'u',
      ),
      workspacePath: '.',
    );
