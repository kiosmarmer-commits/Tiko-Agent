import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late Directory luar;
  late DocsIngestTool tool;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('docs_symlink_test_');
    luar = await Directory.systemTemp.createTemp('docs_symlink_luar_');
    final fts = FtsIndex('${tmp.path}/fts.json');
    final rag = RagPipeline(dense: BruteForceVectorIndex(), lexical: fts);
    tool = DocsIngestTool(rag, workspacePath: tmp.path);
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
    await luar.delete(recursive: true);
  });

  ToolContext ctx() => ToolContext(
        session: Session(id: 's', channel: 'cli', userKey: 'u'),
        workspacePath: tmp.path,
      );

  test('symlink file di workspace yang menunjuk keluar ditolak (fail-closed)',
      () async {
    final rahasia = File('${luar.path}/rahasia.md');
    await rahasia.writeAsString('isi rahasia di luar workspace');
    final link = Link('${tmp.path}/link.md');
    await link.create(rahasia.path);

    final r = await tool.run({'path': 'link.md'}, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('di luar workspace'));
  });

  test('symlink direktori di workspace yang menunjuk keluar ditolak',
      () async {
    await File('${luar.path}/x.md').writeAsString('konten luar');
    await Link('${tmp.path}/docs-luar').create(luar.path);

    final r = await tool.run({'path': 'docs-luar'}, ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('di luar workspace'));
  });

  test('file biasa di dalam workspace tetap bisa diindeks', () async {
    await File('${tmp.path}/normal.md')
        .writeAsString('dokumen biasa tentang pipeline internal.');
    final r = await tool.run({'path': 'normal.md'}, ctx());
    expect(r.isError, isFalse);
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    expect(out['files_indexed'], 1);
  });
}
