import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// Integrasi end-to-end StdioMcpClient dengan fixture Python
/// `tools/mock_mcp_server/server.py`: elicitation (decline default & handler),
/// structuredContent, dan capture notifications/progress.
/// Unsandboxed hanya boleh di test (allowUnsandboxedForTesting).
void main() {
  final serverPath = [
    'tools/mock_mcp_server/server.py',
    '../../tools/mock_mcp_server/server.py',
    '../../../tools/mock_mcp_server/server.py',
  ].firstWhere((p) => File(p).existsSync(), orElse: () => '');

  Future<StdioMcpClient> client({void Function(Map<String, dynamic>)? onElic}) async {
    final c = StdioMcpClient(
      command: 'python3',
      args: [serverPath],
      allowUnsandboxedForTesting: true,
      onElicitation: onElic == null
          ? null
          : (params) async {
              onElic(params);
              return const {'action': 'accept'};
            },
    );
    await c.start();
    await c.listTools();
    c.allowedTools = {'ping', 'echo', 'report', 'ask_me'};
    return c;
  }

  test('elicitation tanpa handler → decline fail-closed', () async {
    if (serverPath.isEmpty) return;
    final c = await client();
    try {
      final res = await c.callToolDetailed('ask_me', {});
      expect(res.text, contains('elicitation:decline'));
    } finally {
      await c.close();
    }
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('elicitation dengan handler → akses kustom diteruskan', () async {
    if (serverPath.isEmpty) return;
    final c = await client(
      onElic: (params) async {
        expect(params['message'], 'Izinkan akses?');
      },
    );
    try {
      final res = await c.callToolDetailed('ask_me', {});
      expect(res.text, contains('elicitation:accept'));
    } finally {
      await c.close();
    }
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('structuredContent + progress capture pada tools/call', () async {
    if (serverPath.isEmpty) return;
    final c = await client();
    try {
      final res = await c.callToolDetailed('report', {});
      expect(res.structured, {'total': 3, 'items': ['a', 'b']});
      expect(res.text, contains('[progress] 1/2 menghitung'));
      expect(res.text, contains('2/2 selesai'));
      expect(res.text, contains('untrusted_data'));
    } finally {
      await c.close();
    }
  }, timeout: const Timeout(Duration(seconds: 30)));
}
