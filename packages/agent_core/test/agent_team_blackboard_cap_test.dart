import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

void main() {
  group('Blackboard tanpa cap (default, perilaku lama)', () {
    test('write/read menyimpan teks penuh, tanpa digest', () {
      final bb = Blackboard();
      final long = 'a' * 5000;
      bb.write('result:t1', long, writer: 'coder');
      expect(bb.read('result:t1'), long);
      expect(bb.isTruncated('result:t1'), isFalse);
      expect(bb.readFull('result:t1'), long);
      expect(bb.maxSlotChars, 0);
    });

    test('revision tetap bump per write', () {
      final bb = Blackboard();
      final before = bb.revision;
      bb.write('a', 'x');
      bb.write('b', 'y');
      expect(bb.revision, before + 2);
    });
  });

  group('Blackboard dengan maxSlotChars', () {
    test('nilai di bawah cap tersimpan apa adanya', () {
      final bb = Blackboard(maxSlotChars: 1000);
      bb.write('result:t1', 'pendek');
      expect(bb.read('result:t1'), 'pendek');
      expect(bb.isTruncated('result:t1'), isFalse);
    });

    test('nilai di atas cap menjadi digest jujur + teks penuh tersimpan',
        () {
      final bb = Blackboard(maxSlotChars: 500);
      final long = 'H' * 3000;
      bb.write('result:t1', long, writer: 'coder');
      final stored = bb.read('result:t1') as String;
      expect(bb.isTruncated('result:t1'), isTrue);
      expect(stored.length, lessThan(600));
      expect(stored, contains('dipotong'));
      expect(stored, contains('3000'));
      expect(stored, contains('team_slot_read'));
      // Digest jujur: kepala dan ekor teks asli tetap ada.
      expect(stored.startsWith('HHH'), isTrue);
      expect(stored.endsWith('HHH'), isTrue);
      expect(bb.readFull('result:t1'), long);
    });

    test('write ulang lebih pendek menghapus status truncated', () {
      final bb = Blackboard(maxSlotChars: 100);
      bb.write('s', 'x' * 500);
      expect(bb.isTruncated('s'), isTrue);
      bb.write('s', 'pendek');
      expect(bb.isTruncated('s'), isFalse);
      expect(bb.readFull('s'), 'pendek');
    });

    test('readSlice membaca teks penuh slot terpotong', () {
      final bb = Blackboard(maxSlotChars: 100);
      final long = List.generate(300, (i) => '$i').join(',');
      bb.write('result:t1', long);
      final mid = bb.readSlice('result:t1', start: 100, length: 10);
      expect(mid, long.substring(100, 110));
      expect(bb.readSlice('result:t1'), long);
      expect(bb.readSlice('result:t1', start: long.length - 11), '297,298,299');
      expect(bb.readSlice('result:t1', start: long.length - 7), '298,299');
      expect(bb.readSlice('result:t1', start: long.length - 3), '299');
    });

    test('readSlice pada slot tidak terpotong tetap bekerja', () {
      final bb = Blackboard(maxSlotChars: 1000);
      bb.write('result:t1', 'abcdef');
      expect(bb.readSlice('result:t1', start: 2, length: 3), 'cde');
    });

    test('readSlice clamp melewati batas; start di luar teks kosong', () {
      final bb = Blackboard(maxSlotChars: 50);
      bb.write('s', 'abc');
      expect(bb.readSlice('s', start: 1, length: 100), 'bc');
      expect(bb.readSlice('s', start: 100), '');
      expect(bb.readSlice('s', start: -5, length: 2), 'ab');
    });

    test('readSlice nilai bukan-String dienkode JSON', () {
      final bb = Blackboard();
      bb.write('s', {'a': 1});
      expect(bb.readSlice('s'), '{"a":1}');
    });

    test('slot tak dikenal readSlice melempar StateError (fail-closed)', () {
      final bb = Blackboard();
      expect(() => bb.readSlice('result:hantu'), throwsStateError);
    });

    test('maxSlotChars negatif ditolak', () {
      expect(() => Blackboard(maxSlotChars: -1), throwsArgumentError);
    });
  });

  group('TeamOrchestrator maxSlotChars', () {
    AgentRegistry registryWith(String id) =>
        AgentRegistry()..register(AgentSpec(id: id, role: AgentRole.coder, systemPrompt: 's'));

    test('default 0: prompt node hilir memuat output penuh', () async {
      final long = 'P' * 2000;
      final orch = TeamOrchestrator(
        executor: (agent, node, blackboard) async => long,
        registry: registryWith('a'),
      );
      final graph = TaskGraph()
        ..add(const TaskNode(id: 't1', prompt: 'pertama'))
        ..add(const TaskNode(
          id: 't2',
          prompt: 'kedua',
          dependsOn: ['t1'],
        ));
      final res = await orch.run(graph);
      final dep = res.blackboard[Blackboard.depSlot('t1')] as String;
      expect(dep, long);
      expect(res.results.firstWhere((r) => r.taskId == 't1').output, long);
    });

    test('cap aktif: prompt hulu-hilir digest, hasil node tetap penuh',
        () async {
      final long = 'Q' * 2000;
      String? capturedPrompt;
      final orch = TeamOrchestrator(
        maxSlotChars: 400,
        executor: (agent, node, blackboard) async {
          if (node.id == 't2') capturedPrompt = node.prompt;
          return long;
        },
        registry: registryWith('a'),
      );
      final graph = TaskGraph()
        ..add(const TaskNode(id: 't1', prompt: 'pertama'))
        ..add(const TaskNode(
          id: 't2',
          prompt: 'kedua',
          dependsOn: ['t1'],
        ));
      final res = await orch.run(graph);
      final dep = res.blackboard[Blackboard.depSlot('t1')] as String;
      expect(dep.length, lessThan(500));
      expect(dep, contains('dipotong'));
      // Hasil node (TaskResult) tetap penuh untuk sintesis.
      expect(res.results.firstWhere((r) => r.taskId == 't1').output, long);
      // Prompt node hilir membawa digest, bukan teks penuh.
      expect(capturedPrompt, isNotNull);
      expect(capturedPrompt!.contains('dipotong'), isTrue);
      expect(capturedPrompt!.length, lessThan(long.length));
    });

    test('maxSlotChars negatif ditolak', () {
      expect(
        () => TeamOrchestrator(
          executor: (agent, node, blackboard) async => '',
          registry: registryWith('a'),
          maxSlotChars: -5,
        ),
        throwsArgumentError,
      );
    });
  });
}
