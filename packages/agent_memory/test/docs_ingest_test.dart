import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late RagPipeline rag;
  late DocsIngestTool tool;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('docs_ingest_test_');
    final fts = FtsIndex('${tmp.path}/fts.json');
    rag = RagPipeline(
      dense: BruteForceVectorIndex(),
      lexical: fts,
    );
    tool = DocsIngestTool(rag, workspacePath: tmp.path);
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  ToolContext _ctx() => ToolContext(
        session: Session(id: 's', channel: 'cli', userKey: 'u'),
        workspacePath: tmp.path,
      );

  test('path di luar workspace ditolak', () async {
    final r = await tool.run({'path': '/etc'}, _ctx());
    expect(r.isError, isTrue);
    expect(r.content, contains('di luar workspace'));
  });

  test('path tidak ada ditolak jujur', () async {
    final r = await tool.run({'path': 'docs/tidak-ada'}, _ctx());
    expect(r.isError, isTrue);
  });

  test('indeks markdown + cari via rag_query', () async {
    await Directory('${tmp.path}/docs').create();
    await File('${tmp.path}/docs/setup.md').writeAsString(
        '# Setup\nGunakan flume pipeline untuk streaming event batch nightly.');
    await File('${tmp.path}/docs/style.md')
        .writeAsString('# Style\nSelalu tulis laporan singkat dan padat.');
    final r = await tool.run({'path': 'docs'}, _ctx());
    expect(r.isError, isFalse);
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    expect(out['files_indexed'], 2);
    expect(out['chunks_total'], greaterThan(0));

    final q = await RagQueryTool(rag).run({'query': 'flume streaming'}, _ctx());
    expect(q.isError, isFalse);
    expect(q.content, contains('flume'));
  });

  test('reindex mengganti isi dokumen tanpa chunk basi', () async {
    await Directory('${tmp.path}/docs').create();
    final f = File('${tmp.path}/docs/guide.md');
    await f.writeAsString(
        'alpha paragraph about sqlite internals. ' * 40);
    await tool.run({'path': 'docs'}, _ctx());
    final count1 = rag.chunks.map((c) => c.text).where((t) => t.contains('sqlite')).length;

    await f.writeAsString('totally new content about mango farming only.');
    await tool.run({'path': 'docs'}, _ctx());
    final stale = rag.chunks.map((c) => c.text).where((t) => t.contains('sqlite')).length;
    final fresh = rag.chunks.map((c) => c.text)
        .where((t) => t.contains('mango farming'))
        .length;
    expect(count1, greaterThan(0));
    expect(stale, 0);
    expect(fresh, greaterThan(0));
  });

  test('HTML di-strip sebelum diindeks', () async {
    await Directory('${tmp.path}/docs').create();
    await File('${tmp.path}/docs/page.html').writeAsString(
        '<html><head><style>.x{color:red}</style></head>'
        '<body><h1>Deploy Guide</h1><p>rollback procedure via git revert</p>'
        '<script>evil()</script></body></html>');
    final r = await tool.run({'path': 'docs'}, _ctx());
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    expect(out['files_indexed'], 1);

    final q = await RagQueryTool(rag).run({'query': 'rollback revert'}, _ctx());
    expect(q.content, contains('rollback'));
    expect(q.content, isNot(contains('evil()')));
    expect(q.content, isNot(contains('color:red')));
  });

  test('ekstensi lain dilewati', () async {
    await Directory('${tmp.path}/docs').create();
    await File('${tmp.path}/docs/data.json').writeAsString('{"a": 1}');
    await File('${tmp.path}/docs/readme.md').writeAsString('readme content here');
    final r = await tool.run({'path': 'docs'}, _ctx());
    final out = jsonDecode(r.content) as Map<String, dynamic>;
    expect(out['files_indexed'], 1);
  });
}
