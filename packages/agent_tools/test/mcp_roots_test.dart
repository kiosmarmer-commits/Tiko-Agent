import 'dart:io';

import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// MCP roots (spesifikasi `roots`): klien mendeklarasikan capability saat
/// initialize, menjawab `roots/list` dari server, dan bisa memberi tahu
/// perubahan via `notifications/roots/list_changed`.
void main() {
  final serverPath = [
    'tools/mock_mcp_server/server.py',
    '../../tools/mock_mcp_server/server.py',
    '../../../tools/mock_mcp_server/server.py',
  ].firstWhere((p) => File(p).existsSync(), orElse: () => '');

  test('roots terjawab: server memanggil roots/list dan menerima daftar root',
      () async {
    if (serverPath.isEmpty) return;
    final c = StdioMcpClient(
      command: 'python3',
      args: [serverPath],
      allowUnsandboxedForTesting: true,
      roots: const [
        McpRoot(uri: 'file:///tmp/proj', name: 'proj'),
        McpRoot(uri: 'file:///tmp/data'),
      ],
    );
    await c.start();
    c.allowedTools = {'roots_probe'};
    try {
      final res = await c.callToolDetailed('roots_probe', {});
      expect(res.text, contains('file:///tmp/proj'));
      expect(res.text, contains('proj'));
      expect(res.text, contains('file:///tmp/data'));
    } finally {
      await c.close();
    }
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('tanpa roots: capability roots tidak dideklarasikan', () async {
    if (serverPath.isEmpty) return;
    final c = StdioMcpClient(
      command: 'python3',
      args: [serverPath],
      allowUnsandboxedForTesting: true,
    );
    await c.start();
    c.allowedTools = {'roots_probe'};
    try {
      final res = await c.callToolDetailed('roots_probe', {});
      // roots/list dijawab dengan daftar kosong (bukan -32601)
      expect(res.text, contains('[]'));
    } finally {
      await c.close();
    }
  }, timeout: const Timeout(Duration(seconds: 30)));
}
