import 'dart:async';
import 'dart:convert';

import 'package:agent_tools/agent_tools.dart';
import 'package:agent_tools/src/mcp/sampling_tools.dart';
import 'package:test/test.dart';

/// Harness in-memory untuk [McpAgent] (pola mcp_agent_server_test.dart).
class _Harness {
  _Harness({
    required List<McpAgentTool> tools,
    List<McpAgentPrompt> prompts = const [],
  }) {
    final input = StreamController<String>();
    agent = McpAgent(
      serverName: 'tiko-agent',
      serverVersion: '0.2.0',
      tools: tools,
      prompts: prompts,
      input: input.stream,
      output: (line) => outputs.add(line),
    );
    this.input = input;
  }

  late final McpAgent agent;
  late final StreamController<String> input;
  final List<String> outputs = [];

  void send(Map<String, dynamic> message) => input.add(jsonEncode(message));

  List<Map<String, dynamic>> get decoded => [
        for (final line in outputs) jsonDecode(line) as Map<String, dynamic>,
      ];

  Map<String, dynamic>? findResult(Object id) {
    for (final m in decoded) {
      if (m['id'] == id && m.containsKey('result')) {
        return m['result'] as Map<String, dynamic>;
      }
    }
    return null;
  }

  Map<String, dynamic>? findError(Object id) {
    for (final m in decoded) {
      if (m['id'] == id && m.containsKey('error')) {
        return m['error'] as Map<String, dynamic>;
      }
    }
    return null;
  }

  Future<void> close() async {
    final serving = agent.serve();
    await input.close();
    await serving;
  }
}

McpAgentTool _enumTool() => McpAgentTool(
      name: 'pkg_lookup',
      description: 'cek paket',
      inputSchema: {
        'type': 'object',
        'properties': {
          'registry': {
            'type': 'string',
            'enum': ['pub', 'npm', 'pypi'],
          },
        },
      },
      handler: (_) async => const McpToolResult(text: 'ok'),
    );

void main() {
  test('MC-1: initialize mendeklarasikan capability completions + logging',
      () async {
    final h = _Harness(tools: [_enumTool()]);
    h.send({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'initialize',
      'params': {'protocolVersion': '2025-11-25'},
    });
    await h.close();
    final caps = h.findResult(1)!['capabilities'] as Map;
    expect(caps.containsKey('completions'), isTrue);
    expect(caps.containsKey('logging'), isTrue);
  });

  test('MC-2: completion/complete enum argumen tool (prefix filter)',
      () async {
    final h = _Harness(tools: [_enumTool()]);
    h.send({
      'jsonrpc': '2.0',
      'id': 2,
      'method': 'completion/complete',
      'params': {
        'ref': {'type': 'ref/tool', 'name': 'pkg_lookup'},
        'argument': {'name': 'registry', 'value': 'p'},
      },
    });
    await h.close();
    final result = h.findResult(2)!;
    final completion = result['completion'] as Map;
    expect(completion['values'], ['pub', 'pypi']);
    expect(completion['hasMore'], isFalse);
    expect(completion['total'], 2);
  });

  test('MC-3: completion/complete tool tak dikenal → error -32602', () async {
    final h = _Harness(tools: [_enumTool()]);
    h.send({
      'jsonrpc': '2.0',
      'id': 3,
      'method': 'completion/complete',
      'params': {
        'ref': {'type': 'ref/tool', 'name': 'nope'},
        'argument': {'name': 'x', 'value': ''},
      },
    });
    await h.close();
    expect(h.findError(3)!['code'], -32602);
  });

  test('MC-4: logging/setLevel valid → result kosong; invalid → -32602',
      () async {
    final h = _Harness(tools: [_enumTool()]);
    final agent = h.agent;
    h.send({
      'jsonrpc': '2.0',
      'id': 4,
      'method': 'logging/setLevel',
      'params': {'level': 'debug'},
    });
    h.send({
      'jsonrpc': '2.0',
      'id': 5,
      'method': 'logging/setLevel',
      'params': {'level': 'megahertz'},
    });
    await h.close();
    expect(h.findResult(4), isEmpty);
    expect(h.findError(5)!['code'], -32602);
    expect(agent.logLevel, 'debug');
  });

  test('MC-5: sampling validator SEP-1577 — valid dan malformed', () {
    final valid = SamplingToolsValidation.validate({
      'tools': [
        {
          'name': 'calc',
          'inputSchema': {'type': 'object'},
        }
      ],
      'toolChoice': 'auto',
    });
    expect(valid, isNull);

    expect(
      SamplingToolsValidation.validate({
        'toolChoice': 'auto',
      }),
      isNotNull,
    );
    expect(
      SamplingToolsValidation.validate({
        'tools': [
          {
            'name': 'calc',
            'inputSchema': {'type': 'object'},
          }
        ],
        'toolChoice': {'type': 'tool', 'name': 'tidak_ada'},
      }),
      isNotNull,
    );
    expect(
      SamplingToolsValidation.validate({
        'tools': [
          {
            'name': 'calc',
            'inputSchema': {'type': 'object'},
          }
        ],
        'toolChoice': {'type': 'tool', 'name': 'calc'},
      }),
      isNull,
    );
    expect(SamplingToolsValidation.chosenTool({
      'tools': [
        {
          'name': 'calc',
          'inputSchema': {'type': 'object'},
        }
      ],
      'toolChoice': {'type': 'tool', 'name': 'calc'},
    }), 'calc');
    expect(
      SamplingToolsValidation.validate({
        'tools': <dynamic>[],
      }),
      isNotNull,
    );
  });
}
