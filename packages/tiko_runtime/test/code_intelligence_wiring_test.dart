import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

/// G1–G3 (docs/39) — wiring runtime: config `lsp:`/`formatter:` terurai
/// benar (valid maupun invalid), todo tools selalu terdaftar, tool `lsp`
/// hanya bila config ada, dan hook pasca-edit benar-benar men-format file.
void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko-codeintel-wiring-');
  });

  tearDown(() async {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  String configBody(String extra) => '''
workspace: .
storage:
  data_dir: ${temp.path}/.tiko-data
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
$extra
''';

  test('config lsp: + formatter: + api.discovery terurai benar', () {
    final (cfg, issues) = TikoConfig.parse(configBody('''
lsp:
  dart:
    command: [dart, language-server, --lsp]
    extensions: [.dart]
formatter:
  .py: [black, {file}]
api:
  discovery: true
  discovery_port: 47900
'''));
    expect(issues, isEmpty);
    expect(cfg.lspServers, hasLength(1));
    expect(cfg.lspServers.first.id, 'dart');
    expect(cfg.lspServers.first.command, ['dart', 'language-server', '--lsp']);
    expect(cfg.lspServers.first.extensions, ['.dart']);
    expect(cfg.formatterRules['.py'], ['black', '{file}']);
    expect(cfg.apiDiscovery, isTrue);
    expect(cfg.discoveryPort, 47900);
  });

  test('config invalid lsp/formatter -> issue jelas (fail-closed)', () {
    final (_, issues) = TikoConfig.parse(configBody('''
lsp:
  py:
    command: []
    extensions: [py]
formatter:
  .go: [gofmt]
'''));
    expect(issues.any((i) => i.path == 'lsp.py.command'), isTrue,
        reason: 'command kosong harus dilaporkan');
    expect(issues.any((i) => i.path == 'lsp.py.extensions'), isTrue,
        reason: 'ekstensi tanpa titik harus dilaporkan');
    expect(issues.any((i) => i.path == 'formatter..go'), isTrue,
        reason: 'argv tanpa {file} harus dilaporkan');
  });

  test('runtime: todo_write/todo_read selalu; lsp hanya bila config ada',
      () async {
    final withLsp = await TikoRuntime.create(
      configPath: _writeConfigFile(
        temp,
        configBody('''
lsp:
  dart:
    command: [dart-language-server]
    extensions: [.dart]
'''),
      ),
      allowInvalidConfig: true,
    );
    expect(withLsp.registry.get('todo_write'), isA<TodoWriteTool>());
    expect(withLsp.registry.get('todo_read'), isA<TodoReadTool>());
    expect(withLsp.registry.get('lsp'), isA<LspTool>());
    expect(withLsp.lspManager, isNotNull);
    await withLsp.close();

    final withoutLsp = await TikoRuntime.create(
      configPath: _writeConfigFile(temp, configBody('')),
      allowInvalidConfig: true,
    );
    expect(withoutLsp.registry.get('todo_write'), isA<TodoWriteTool>());
    expect(withoutLsp.registry.get('lsp'), isNull,
        reason: 'tanpa config lsp:, tool lsp tidak diregistrasi');
    expect(withoutLsp.lspManager, isNull);
    await withoutLsp.close();
  });

  test('afterEdit hook: write_file memformat file via rule formatter',
      () async {
    final rt = await TikoRuntime.create(
      configPath: _writeConfigFile(
        temp,
        configBody('''
formatter:
  .md: [cat, {file}]
'''),
      ),
      allowInvalidConfig: true,
    );
    final write = rt.registry.get('write_file');
    expect(write, isNotNull);
    final file = File('${temp.path}/catatan.md');
    final result = await write!.run(
      {'path': 'catatan.md', 'content': 'isi catatan'},
      ToolContext(
        session: Session(id: 's1', channel: 'cli', userKey: 'u1'),
        workspacePath: temp.path,
      ),
    );
    expect(result.isError, isFalse);
    expect(result.content, contains('formatted via cat'));
    expect(file.existsSync(), isTrue);
    await rt.close();
  });
}

String _writeConfigFile(Directory temp, String body) {
  final file = File(
    '${temp.path}/agent-${DateTime.now().microsecondsSinceEpoch}.yaml',
  );
  file.writeAsStringSync(body);
  return file.path;
}
