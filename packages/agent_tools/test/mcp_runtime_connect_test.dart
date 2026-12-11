import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  ToolContext ctx() => ToolContext(
        session: Session(id: 's1', channel: 'cli', userKey: 'local'),
        workspacePath: '.',
      );

  McpConnectTool tool(Directory dir) => McpConnectTool(
        loader: McpToolLoader(ToolRegistry(), sandbox: SandboxRunner()),
        registry: ToolRegistry(),
        catalog: McpRuntimeCatalog('${dir.path}/mcp_runtime.json'),
        sandboxKind: SandboxKind.none, // stdio harus ditolak fail-closed
      );

  test('connect menolak allowlist kosong (fail-closed)', () async {
    final dir = await Directory.systemTemp.createTemp('tiko_mcpconn_');
    addTearDown(() => dir.delete(recursive: true));
    final t = tool(dir);
    final res = await t.run({
      'action': 'connect',
      'id': 'srv',
      'type': 'stdio',
      'command': 'python3',
      'allow': <String>[],
    }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('allowlist'));
    // Tidak ada yang persisten.
    expect(McpRuntimeCatalog('${dir.path}/mcp_runtime.json').load(), isEmpty);
  });

  test('connect menolak http tanpa https', () async {
    final dir = await Directory.systemTemp.createTemp('tiko_mcpconn_');
    addTearDown(() => dir.delete(recursive: true));
    final res = await tool(dir).run({
      'action': 'connect',
      'id': 'srv',
      'type': 'http',
      'url': 'http://mcp.example.test/mcp',
      'allow': ['ping'],
    }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('https'));
  });

  test('connect stdio ditolak tanpa sandbox; tidak ada katalog', () async {
    final dir = await Directory.systemTemp.createTemp('tiko_mcpconn_');
    addTearDown(() => dir.delete(recursive: true));
    final res = await tool(dir).run({
      'action': 'connect',
      'id': 'localsrv',
      'type': 'stdio',
      'command': 'python3',
      'args': ['-V'],
      'allow': ['ping'],
    }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('sandbox'));
    expect(McpRuntimeCatalog('${dir.path}/mcp_runtime.json').load(), isEmpty);
  });

  test('disconnect id tak dikenal → error jujur, katalog tetap', () async {
    final dir = await Directory.systemTemp.createTemp('tiko_mcpconn_');
    addTearDown(() => dir.delete(recursive: true));
    final cat = McpRuntimeCatalog('${dir.path}/mcp_runtime.json');
    cat.add({
      'id': 'existing',
      'type': 'http',
      'url': 'https://mcp.example.test/mcp',
      'allow': ['ping'],
      'risk': 'high',
      'enabled': true,
    });
    final res = await tool(dir).run({
      'action': 'disconnect',
      'id': 'ghost',
    }, ctx());
    expect(res.isError, isTrue);
    expect(res.content, contains('tidak aktif'));
    expect(cat.load(), hasLength(1));
  });

  test('list mengembalikan status loader + katalog runtime', () async {
    final dir = await Directory.systemTemp.createTemp('tiko_mcpconn_');
    addTearDown(() => dir.delete(recursive: true));
    final res = await tool(dir).run({'action': 'list'}, ctx());
    expect(res.isError, isFalse);
    expect(res.content, contains('loader'));
    expect(res.content, contains('runtime_catalog'));
  });

  test('katalog add/remove idempoten', () {
    final dir = Directory.systemTemp.createTempSync('tiko_mcpconn_');
    addTearDown(() => dir.delete(recursive: true));
    final cat = McpRuntimeCatalog('${dir.path}/mcp_runtime.json');
    final cfg = {'id': 'a', 'type': 'http', 'url': 'https://x.test', 'allow': ['p']};
    cat.add(cfg);
    cat.add(cfg); // dedup by id
    expect(cat.load(), hasLength(1));
    expect(cat.remove('a'), isTrue);
    expect(cat.remove('a'), isFalse);
    expect(cat.load(), isEmpty);
  });
}
