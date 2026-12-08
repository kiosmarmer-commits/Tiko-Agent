import 'dart:async';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// G1 (docs/39) — paritas OpenCode: client LSP + diagnostics loop.
/// Server LSP dipalsukan via [FakeChannel] in-memory agar test deterministik.

class FakeChannel implements LspChannel {
  final _controller = StreamController<Object>.broadcast();
  bool closed = false;

  @override
  Stream<Object> get messages => _controller.stream;

  @override
  Future<void> send(Object json) async {
    if (closed) return;
    if (json is! Map) return;
    final id = json['id'];
    final method = json['method'];
    if (method == 'initialize') {
      _controller.add({
        'jsonrpc': '2.0',
        'id': id,
        'result': {'capabilities': {}},
      });
      return;
    }
    if (method == 'textDocument/hover') {
      _controller.add({
        'jsonrpc': '2.0',
        'id': id,
        'result': {
          'contents': {'value': 'String builtin dart:core'},
        },
      });
      return;
    }
    if (method == 'textDocument/didOpen' ||
        method == 'textDocument/didChange') {
      final uri =
          ((((json['params'] as Map?)?['textDocument']) as Map?)?['uri'])
              ?.toString();
      // Push TANPA menunggu: send() segera selesai supaya subscriber
      // `diagnostics()` sempat terpasang sebelum notifikasi tiba
      // (broadcast stream tanpa buffer).
      Future<void>.delayed(const Duration(milliseconds: 20)).then((_) {
        _controller.add({
          'jsonrpc': '2.0',
          'method': 'textDocument/publishDiagnostics',
          'params': {
            'uri': uri,
            'diagnostics': [
              {
                'range': {
                  'start': {'line': 2, 'character': 4},
                },
                'severity': 1,
                'message': 'Undefined name foo',
                'source': 'fake-lsp',
              },
              {
                'range': {
                  'start': {'line': 5, 'character': 0},
                },
                'severity': 2,
                'message': 'unused import',
              },
            ],
          },
        });
      });
    }
  }

  @override
  Future<void> close() async {
    closed = true;
    await _controller.close();
  }
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('code_intel_test');
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  LspManager manager({Future<bool> Function(String)? binaryResolver}) {
    return LspManager(
      servers: [
        const LspServerConfig(
          id: 'dart',
          command: ['dart-language-server'],
          extensions: ['.dart'],
        ),
      ],
      channelFactory: (command, args) async => FakeChannel(),
      binaryResolver: binaryResolver ?? (_) async => true,
    );
  }

  test('handshake + diagnostics terurai dari publishDiagnostics', () async {
    final mgr = manager();
    final handle = await mgr.handleForPath('${tmp.path}/main.dart');
    expect(handle, isNotNull);
    handle!.timeout = const Duration(seconds: 5);
    final diags = await handle.diagnostics(
      '${tmp.path}/main.dart',
      text: 'void main() {\n  foo();\n}\n',
    );
    expect(diags, hasLength(2));
    expect(diags[0].severity, 1);
    expect(diags[0].line, 2);
    expect(diags[0].source, 'fake-lsp');
    expect(diags[0].toString(), contains('L3:C5'));
    expect(diags[0].severityLabel, 'error');
    expect(diags[1].severityLabel, 'warning');
    await mgr.close();
  });

  test('hover mengembalikan isi contents.value', () async {
    final mgr = manager();
    final handle = await mgr.handleForPath('${tmp.path}/a.dart');
    handle!.timeout = const Duration(seconds: 5);
    final hover = await handle.hover('${tmp.path}/a.dart', 0, 0);
    expect(hover, 'String builtin dart:core');
    await mgr.close();
  });

  test('fail-closed: binary tidak tersedia -> handle null', () async {
    final mgr = manager(binaryResolver: (_) async => false);
    final handle = await mgr.handleForPath('${tmp.path}/main.dart');
    expect(handle, isNull);
  });

  test('fail-closed: ekstensi tidak dikenali -> config null', () async {
    final mgr = manager();
    expect(mgr.configForPath('${tmp.path}/readme.md'), isNull);
    final handle = await mgr.handleForPath('${tmp.path}/readme.md');
    expect(handle, isNull);
  });

  test('LspTool servers listing', () async {
    final tool = LspTool(manager());
    final result = await tool.run(
      {'action': 'servers'},
      ToolContext(
        session: Session(id: 's1', channel: 'cli', userKey: 'u1'),
        workspacePath: tmp.path,
      ),
    );
    expect(result.isError, isFalse);
    expect(result.content, contains('dart'));
  });

  test('FormatterEngine: dart format nyata pada file .dart', () async {
    final file = File('${tmp.path}/ugly.dart');
    await file.writeAsString('void  main(  ) {   }\n');
    final engine = FormatterEngine({'.dart': ['dart', 'format', '{file}']});
    final note = await engine.formatFile(file.path);
    expect(note, 'formatted via dart');
    final formatted = await file.readAsString();
    expect(formatted, isNot(contains('void  main')));
  });

  test('FormatterEngine: ekstensi tanpa rule -> pesan kosong', () async {
    final engine = FormatterEngine({'.dart': ['dart', 'format', '{file}']});
    expect(engine.handlesPath('${tmp.path}/a.txt'), isFalse);
    expect(await engine.formatFile('${tmp.path}/a.txt'), '');
  });

  test('FormatterEngine: rule tanpa {file} ditolak saat konstruksi', () {
    expect(
      () => FormatterEngine({'.py': ['black']}),
      throwsArgumentError,
    );
  });

  test('makeAfterEditHook: formatter + diagnostics digabung', () async {
    final file = File('${tmp.path}/hook.dart');
    await file.writeAsString('void  main(  ) {   }\n');
    final mgr = manager();
    final hook = makeAfterEditHook(
      lsp: mgr,
      formatter: FormatterEngine({'.dart': ['dart', 'format', '{file}']}),
    );
    expect(hook, isNotNull);
    final note = await hook!(file.path);
    expect(note, isNotNull);
    expect(note, contains('formatted via dart'));
    expect(note, contains('lsp diagnostics'));
    await mgr.close();
  });

  test('makeAfterEditHook: tanpa keduanya -> null (perilaku lama)', () {
    expect(makeAfterEditHook(), isNull);
  });
}
