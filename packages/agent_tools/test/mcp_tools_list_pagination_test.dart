import 'dart:async';
import 'dart:convert';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// Harness in-memory untuk [McpAgent] (pola sama dengan
/// `mcp_agent_server_test.dart`).
class _Harness {
  _Harness({required List<McpAgentTool> tools}) {
    final input = StreamController<String>();
    agent = McpAgent(
      serverName: 't',
      serverVersion: '1',
      tools: tools,
      input: input.stream,
      output: (line) => outputs.add(line),
    );
    this.input = input;
    serving = agent.serve();
  }

  late final McpAgent agent;
  late final StreamController<String> input;
  late final Future<void> serving;
  final List<String> outputs = [];

  void send(Map<String, dynamic> message) => input.add(jsonEncode(message));

  /// Tunggu sampai respons ke-i (0-based) tersedia.
  Future<void> pump(int responses) async {
    for (var i = 0; i < 50; i++) {
      if (outputs.length >= responses) return;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    fail('menunggu $responses respons timeout (dapat ${outputs.length})');
  }

  Map<String, dynamic> result(int id) =>
      decoded.firstWhere((m) => m['id'] == id && m.containsKey('result'))['result']
          as Map<String, dynamic>;

  Map<String, dynamic> error(int id) =>
      decoded.firstWhere((m) => m['id'] == id && m.containsKey('error'))['error']
          as Map<String, dynamic>;

  List<Map<String, dynamic>> get decoded => [
        for (final line in outputs) jsonDecode(line) as Map<String, dynamic>,
      ];

  Future<void> close() async {
    await input.close();
    await serving;
  }
}

McpAgentTool _tool(String name, {String category = ''}) => McpAgentTool(
      name: name,
      description: 'Deskripsi $name',
      inputSchema: const {'type': 'object', 'properties': {}},
      category: category,
      handler: (_) async => const McpToolResult(text: 'ok'),
    );

void main() {
  test('R2: tools/list tanpa params → list penuh (backward compatible)',
      () async {
    final harness = _Harness(
      tools: [_tool('a'), _tool('b'), _tool('c')],
    );
    harness.send({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'tools/list',
      'params': <String, dynamic>{},
    });
    await harness.pump(1);
    final result = harness.result(1);
    expect((result['tools'] as List).length, 3);
    expect(result.containsKey('nextCursor'), isFalse);
    await harness.close();
  });

  test('R2: limit + nextCursor mem-paginate tools/list', () async {
    final harness = _Harness(
      tools: [_tool('a'), _tool('b'), _tool('c'), _tool('d')],
    );
    harness.send({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'tools/list',
      'params': {'limit': 2},
    });
    await harness.pump(1);
    final page1 = harness.result(1);
    expect((page1['tools'] as List).map((t) => t['name']), ['a', 'b']);
    expect(page1['nextCursor'], isA<String>());

    harness.send({
      'jsonrpc': '2.0',
      'id': 2,
      'method': 'tools/list',
      'params': {'limit': 2, 'cursor': page1['nextCursor']},
    });
    await harness.pump(2);
    final page2 = harness.result(2);
    expect((page2['tools'] as List).map((t) => t['name']), ['c', 'd']);
    expect(page2.containsKey('nextCursor'), isFalse);
    await harness.close();
  });

  test('R2: filter category hanya mengembalikan tool kategori itu', () async {
    final harness = _Harness(
      tools: [
        _tool('fs_read', category: 'filesystem'),
        _tool('fs_write', category: 'filesystem'),
        _tool('web_search', category: 'web'),
        _tool('tiko_chat'),
      ],
    );
    harness.send({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'tools/list',
      'params': {'category': 'filesystem'},
    });
    await harness.pump(1);
    final result = harness.result(1);
    expect(
      (result['tools'] as List).map((t) => (t as Map)['name']),
      ['fs_read', 'fs_write'],
    );
    for (final t in result['tools'] as List) {
      expect((t as Map)['category'], 'filesystem');
    }
    await harness.close();
  });

  test('R2: cursor tidak valid → error -32602 (fail-closed)', () async {
    final harness = _Harness(tools: [_tool('a')]);
    harness.send({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'tools/list',
      'params': {'cursor': 'bukan-cursor!!'},
    });
    await harness.pump(1);
    expect(harness.error(1)['code'], -32602);
    await harness.close();
  });

  test('R2: encode/decode cursor roundtrip + payload asing → null', () {
    final cursor = encodeToolsListCursor(7);
    expect(decodeToolsListCursor(cursor), 7);
    expect(decodeToolsListCursor(base64.encode(utf8.encode('x1:7'))), isNull);
    expect(decodeToolsListCursor('%%%'), isNull);
  });
}
