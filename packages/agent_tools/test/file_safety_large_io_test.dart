import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  late Directory workspace;
  late ToolContext context;

  setUp(() {
    workspace = Directory.systemTemp.createTempSync('tiko_file_large_');
    context = ToolContext(
      session: Session(id: 's', channel: 'cli', userKey: 'u'),
      workspacePath: workspace.path,
    );
  });

  tearDown(() {
    workspace.deleteSync(recursive: true);
  });

  test('file_browser dan diff_files menolak file sensitif', () async {
    File('${workspace.path}/.env').writeAsStringSync('SECRET=do-not-read');
    final browser = FileBrowserTool();
    final preview = await browser.run({
      'action': 'preview',
      'path': '.env',
    }, context);
    expect(preview.isError, isTrue);
    expect(preview.content, isNot(contains('do-not-read')));

    File('${workspace.path}/safe.txt').writeAsStringSync('safe');
    final diff = DiffFilesTool(workspaceRoot: workspace.path);
    final result = await diff.run({'a': '.env', 'b': 'safe.txt'}, context);
    expect(result.isError, isTrue);
    expect(result.content, contains('Read denied'));
  });

  test('move_copy dan delete_file menangani directory', () async {
    final source = Directory('${workspace.path}/source');
    await source.create();
    await File('${source.path}/nested.txt').writeAsString('nested');
    final move = MoveCopyTool(workspaceRoot: workspace.path);
    final moved = await move.run({
      'src': 'source',
      'dest': 'destination',
      'mode': 'move',
    }, context);
    expect(moved.isError, isFalse);
    expect(await source.exists(), isFalse);
    expect(
      await File('${workspace.path}/destination/nested.txt').readAsString(),
      'nested',
    );

    final delete = DeleteFileTool(workspaceRoot: workspace.path);
    final deleted = await delete.run({'path': 'destination'}, context);
    expect(deleted.isError, isFalse);
    expect(await Directory('${workspace.path}/destination').exists(), isFalse);
    final trashEntries = await Directory(
      '${workspace.path}/data/trash',
    ).list().toList();
    expect(trashEntries, hasLength(1));
    expect(trashEntries.single, isA<Directory>());
  });

  test('move_copy dan delete_file menolak path sensitif', () async {
    File('${workspace.path}/.env').writeAsStringSync('SECRET=x');
    final move = MoveCopyTool(workspaceRoot: workspace.path);
    final moved = await move.run({
      'src': '.env',
      'dest': 'copy.env',
      'mode': 'copy',
    }, context);
    expect(moved.isError, isTrue);
    expect(File('${workspace.path}/copy.env').existsSync(), isFalse);

    final delete = DeleteFileTool(workspaceRoot: workspace.path);
    final deleted = await delete.run({'path': '.env'}, context);
    expect(deleted.isError, isTrue);
    expect(File('${workspace.path}/.env').existsSync(), isTrue);
  });

  test(
    'read_file dan diff_files memproses file besar secara bounded',
    () async {
      final buffer = StringBuffer();
      for (var i = 0; i < 12000; i++) {
        buffer.writeln('line-$i-${'x' * 100}');
      }
      final large = File('${workspace.path}/large.txt');
      await large.writeAsString(buffer.toString());
      final read = ReadFileTool(workspaceRoot: workspace.path);
      final page = await read.run({
        'path': 'large.txt',
        'offset': 12000,
        'limit': 5,
      }, context);
      expect(page.isError, isFalse);
      expect(page.content, contains('line-11999'));
      expect(page.content, contains('dari 12000'));

      final other = File('${workspace.path}/other.txt');
      await other.writeAsString(
        buffer.toString().replaceFirst('line-0', 'changed-0'),
      );
      final diff = DiffFilesTool(workspaceRoot: workspace.path);
      final result = await diff.run({
        'a': 'large.txt',
        'b': 'other.txt',
      }, context);
      expect(result.isError, isFalse);
      expect(
        result.content,
        anyOf(contains('diff streaming'), contains('changed-0')),
      );
    },
  );

  test('paging besar berhenti setelah halaman tanpa total eksak', () async {
    final file = File('${workspace.path}/paging.txt');
    final buffer = StringBuffer();
    for (var i = 0; i < 5000; i++) {
      buffer.writeln('line-$i');
    }
    await file.writeAsString(buffer.toString());

    final page = await FileTextIO.readLinePage(
      file,
      limit: 10,
      exactTotal: false,
    );
    expect(page.lines, hasLength(10));
    expect(page.totalKnown, isFalse);
    expect(page.hasMore, isTrue);
    expect(page.totalLines, 11);

    final tail = await FileTextIO.readLinePage(
      file,
      offset: 4990,
      limit: 20,
      exactTotal: false,
    );
    expect(tail.totalKnown, isTrue);
    expect(tail.totalLines, 5000);
    expect(tail.lines, hasLength(10));
    expect(tail.hasMore, isFalse);
  });

  test('Termux file actions di-jail dan berisiko tinggi', () async {
    final tool = TermuxTool();
    expect(tool.spec.risk, 'high');
    final outside = await tool.run({
      'action': 'read_file',
      'path': '../outside.txt',
    }, context);
    expect(outside.isError, isTrue);

    File('${workspace.path}/.env').writeAsStringSync('SECRET=x');
    final sensitive = await tool.run({
      'action': 'read_file',
      'path': '.env',
    }, context);
    expect(sensitive.isError, isTrue);

    final written = await tool.run({
      'action': 'write_file',
      'path': 'notes/today.txt',
      'content': 'aman',
    }, context);
    expect(written.isError, isFalse);
    expect(
      await File('${workspace.path}/notes/today.txt').readAsString(),
      'aman',
    );
  });
}
