import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// docs/129 — full AST untuk file Dart via `package:analyzer`:
/// simbol/referensi/invoke berasal dari node AST (komentar & string literal
/// tidak menghasilkan apa pun), caller invoke top-level = `<top-level>`,
/// region chunking mengenali signature multi-baris, dan sintaks rusak tetap
/// fail-soft. Bahasa non-Dart tetap jalur regex lama.
void main() {
  late Directory root;
  late ToolContext ctx;

  setUp(() {
    root = Directory.systemTemp.createTempSync('tiko_ast_dart_');
    ctx = ToolContext(
      session: Session(id: 's-ast', channel: 'cli', userKey: 'u1'),
      workspacePath: root.path,
    );
    File('${root.path}/a.dart').writeAsStringSync('''class Alpha {
  void run() {
    helper();
  }
}

void helper() {
  // Alpha(); komentar
  final s = 'Alpha(); string';
}

void beta() {
  Alpha();
}

final top = Alpha();
''');
  });

  tearDown(() {
    root.deleteSync(recursive: true);
  });

  test('map: simbol dari node AST (class + method + function)', () async {
    final tool = CodeContextTool(workspaceRoot: root.path);
    final res = await tool.run({'action': 'map'}, ctx);
    expect(res.isError, isFalse);
    expect(res.content, contains('class Alpha'));
    expect(res.content, contains('void run()'));
    expect(res.content, contains('void helper()'));
    expect(res.content, contains('void beta()'));
    // Komentar/string bukan simbol.
    expect(res.content, isNot(contains('Alpha(); komentar')));
  });

  test('find: hanya definisi, bukan situs pakai', () async {
    final tool = CodeContextTool(workspaceRoot: root.path);
    final res = await tool.run({'action': 'find', 'symbol': 'Alpha'}, ctx);
    expect(res.isError, isFalse);
    expect(res.content, contains('a.dart:1: class Alpha {'));
    expect(res.content, isNot(contains('a.dart:13:')));
    expect(res.content, isNot(contains('a.dart:16:')));
  });

  test('refs: termasuk definisi + invoke, mengecualikan komentar/string',
      () async {
    final tool = CodeContextTool(workspaceRoot: root.path);
    final res = await tool.run({'action': 'refs', 'symbol': 'Alpha'}, ctx);
    expect(res.isError, isFalse);
    expect(res.content, contains('a.dart:1:')); // deklarasi class
    expect(res.content, contains('a.dart:13:')); // invoke di beta
    expect(res.content, contains('a.dart:16:')); // invoke top-level
    expect(res.content, isNot(contains('a.dart:8:'))); // komentar
    expect(res.content, isNot(contains('a.dart:9:'))); // string literal
  });

  test('graph: edge dari invoke aktual; komentar/string tidak membuat edge',
      () async {
    final tool = CodeContextTool(workspaceRoot: root.path);
    final all = await tool.run({'action': 'graph'}, ctx);
    expect(all.isError, isFalse);
    // run->helper, beta->Alpha, <top-level>->Alpha. Komentar `Alpha();`
    // dan string `'Alpha();'` di helper TIDAK menghasilkan edge.
    expect(all.content, contains('call_graph: 3 edge'));
    expect(all.content, isNot(contains('helper -> Alpha')));

    final helper = await tool.run(
        {'action': 'graph', 'symbol': 'helper'}, ctx);
    expect(helper.content, contains('callees (0):'));
    expect(helper.content, contains('callers (1):'));
    expect(helper.content, contains('  run -> helper'));

    final alpha = await tool.run(
        {'action': 'graph', 'symbol': 'Alpha'}, ctx);
    expect(alpha.content, contains('callers (2):'));
    expect(alpha.content, contains('  beta -> Alpha'));
    expect(alpha.content, contains('  <top-level> -> Alpha'));
  });

  test('sintaks rusak: fail-soft, tool tetap jalan tanpa error', () async {
    File('${root.path}/broken.dart').writeAsStringSync('class {');
    final tool = CodeContextTool(workspaceRoot: root.path);
    final res = await tool.run({'action': 'map'}, ctx);
    expect(res.isError, isFalse);
    expect(res.content, contains('class Alpha'));
  });

  test('code_search: region AST mengenali signature multi-baris', () async {
    File('${root.path}/multi.dart').writeAsStringSync('''class Box {
  Future<void> send(
    String url,
  ) async {
    await post(url);
  }
}
''');
    final tool = CodeSearchTool(workspaceRoot: root.path);
    final res = await tool.run({'query': 'send url', 'limit': 5}, ctx);
    expect(res.isError, isFalse);
    // Method send mendeklarasikan region baris 2-6 (termasuk kurung tutup);
    // heuristik lama akan menggabungkan seluruh class menjadi satu region.
    expect(res.content, contains('multi.dart:2-6'));
  });

  test('bahasa non-Dart tetap jalur regex lama', () async {
    File('${root.path}/x.py').writeAsStringSync('''class PyClass:
    def deploy(self):
        return 1
''');
    final tool = CodeContextTool(workspaceRoot: root.path);
    final res = await tool.run({'action': 'map'}, ctx);
    expect(res.isError, isFalse);
    expect(res.content, contains('class PyClass'));
    expect(res.content, contains('def deploy'));
  });
}
