import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// G3 (docs/39) — todo tool per-sesi ala OpenCode: write-replaces,
/// validasi ketat, key = session id.
void main() {
  ToolContext ctx(String id) => ToolContext(
        session: Session(id: id, channel: 'cli', userKey: 'u1'),
        workspacePath: '.',
      );

  test('write-replaces + read roundtrip', () async {
    final store = TodoStore();
    final write = TodoWriteTool(store);
    final read = TodoReadTool(store);

    final r1 = await write.run(
      {
        'items': [
          {'content': 'baca config', 'status': 'completed'},
          {'content': 'perbaiki bug', 'status': 'in_progress'},
          {'content': 'tulis test', 'status': 'pending'},
        ],
      },
      ctx('s1'),
    );
    expect(r1.isError, isFalse);

    final r2 = await read.run({}, ctx('s1'));
    expect(r2.isError, isFalse);
    expect(r2.content, contains('baca config'));
    expect(r2.content, contains('perbaiki bug'));
    expect(r2.content, contains('◐')); // icon in_progress
  });

  test('key per-sesi: sesi lain tidak melihat todo sesi ini', () async {
    final store = TodoStore();
    final write = TodoWriteTool(store);
    final read = TodoReadTool(store);
    await write.run(
      {
        'items': [
          {'content': 'tugas sesi A', 'status': 'pending'},
        ],
      },
      ctx('a'),
    );
    final other = await read.run({}, ctx('b'));
    expect(other.content, contains('belum ada'));
  });

  test('status tidak valid -> error per-item yang jelas', () async {
    final write = TodoWriteTool(TodoStore());
    final r = await write.run(
      {
        'items': [
          {'content': 'x', 'status': 'selesai'},
        ],
      },
      ctx('s1'),
    );
    expect(r.isError, isTrue);
    expect(r.content, contains('status todo harus salah satu dari'));
    expect(r.content, contains('pending, in_progress, completed, cancelled'));
  });

  test('content kosong / >500 karakter ditolak', () async {
    final write = TodoWriteTool(TodoStore());
    final empty = await write.run(
      {
        'items': [
          {'content': '   ', 'status': 'pending'},
        ],
      },
      ctx('s1'),
    );
    expect(empty.isError, isTrue);

    final long = await write.run(
      {
        'items': [
          {'content': 'a' * 501, 'status': 'pending'},
        ],
      },
      ctx('s1'),
    );
    expect(long.isError, isTrue);
  });

  test('maksimal 64 item (kelebihan -> ArgumentError)', () {
    final store = TodoStore();
    expect(
      () => store.set('s1', [
            for (var i = 0; i < 65; i++)
              TodoItem(content: 't$i', status: 'pending'),
          ]),
      throwsArgumentError,
    );
    store.set(
      's1',
      [for (var i = 0; i < 64; i++) TodoItem(content: 't$i', status: 'pending')],
    );
    expect(store.get('s1'), hasLength(64));
  });

  test('onUpdated callback terpanggil dengan item terbaru', () async {
    final store = TodoStore();
    final seen = <List<TodoItem>>[];
    final write = TodoWriteTool(store, onUpdated: (_, items) => seen.add(items));
    await write.run(
      {
        'items': [
          {'content': 'satu', 'status': 'in_progress'},
        ],
      },
      ctx('s1'),
    );
    expect(seen, hasLength(1));
    expect(seen.first.single.content, 'satu');
  });

  test('read tanpa todo -> pesan kosong yang ramah', () async {
    final r = await TodoReadTool(TodoStore()).run({}, ctx('kosong'));
    expect(r.isError, isFalse);
    expect(r.content, contains('belum ada'));
  });
}
