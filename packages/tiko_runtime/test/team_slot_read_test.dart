import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

void main() {
  Session session() => Session(id: 's-test', channel: 'cli', userKey: 'tester');

  group('TeamSlotReadTool', () {
    test('baca potongan slot terpotong dengan header jujur', () async {
      final bb = Blackboard(maxSlotChars: 100);
      final long = List.generate(300, (i) => '$i').join(',');
      bb.write('result:t1', long);
      final tool = TeamSlotReadTool(blackboard: bb);
      expect(tool.spec.name, 'team_slot_read');
      expect(tool.spec.parallelSafe, isTrue);
      final res = await tool.run(
        {'slot': 'result:t1', 'start': 100, 'length': 10},
        ToolContext(session: session(), workspacePath: '/tmp'),
      );
      expect(res.isError, isFalse);
      expect(res.content, contains(long.substring(100, 110)));
      expect(res.content, startsWith('[result:t1 | potongan 100..110 dari'));
    });

    test('slot tidak terpotong tetap bisa dibaca', () async {
      final bb = Blackboard();
      bb.write('dep:t1', 'halo dunia');
      final tool = TeamSlotReadTool(blackboard: bb);
      final res = await tool.run(
        {'slot': 'dep:t1'},
        ToolContext(session: session(), workspacePath: '/tmp'),
      );
      expect(res.isError, isFalse);
      expect(res.content, contains('halo dunia'));
    });

    test('slot tak dikenal → error fail-closed, bukan exception', () async {
      final tool = TeamSlotReadTool(blackboard: Blackboard());
      final res = await tool.run(
        {'slot': 'result:hantu'},
        ToolContext(session: session(), workspacePath: '/tmp'),
      );
      expect(res.isError, isTrue);
      expect(res.content, contains('tidak ada'));
    });

    test('argumen tidak valid → error fail-closed', () async {
      final bb = Blackboard()..write('s', 'isi');
      final tool = TeamSlotReadTool(blackboard: bb);
      final ctx = ToolContext(session: session(), workspacePath: '/tmp');
      expect((await tool.run({'slot': ''}, ctx)).isError, isTrue);
      expect((await tool.run({}, ctx)).isError, isTrue);
      expect(
        (await tool.run({'slot': 's', 'start': 'bukan-int'}, ctx)).isError,
        isTrue,
      );
      expect(
        (await tool.run({'slot': 's', 'length': 1.5}, ctx)).isError,
        isTrue,
      );
    });

    test('potongan sangat besar di-clamp ke maxSliceChars', () async {
      final bb = Blackboard();
      final long = 'z' * (TeamSlotReadTool.maxSliceChars + 5000);
      bb.write('s', long);
      final tool = TeamSlotReadTool(blackboard: bb);
      final res = await tool.run(
        {'slot': 's'},
        ToolContext(session: session(), workspacePath: '/tmp'),
      );
      expect(res.isError, isFalse);
      expect(res.content.length, lessThan(long.length));
      expect(res.content, contains('dipotong ke'));
    });
  });
}
