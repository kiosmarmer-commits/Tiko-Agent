import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

/// Benchmark gate token-efficiency (docs/51–54): gate deterministik yang
/// GAGAL bila mekanisme hemat token kehilangan efektivitasnya (regresi ke
/// perilaku tanpa penghematan). Semua kasus deterministik, tanpa LLM.
void main() {
  group('gate: blackboard slot-cap (docs/51)', () {
    test('cap memotong prompt dependensi >80% tanpa kehilangan akses', () {
      final bb = Blackboard(maxSlotChars: 6000);
      final output = List.generate(40000, (i) => 'a').join();
      bb.write('dep:t1', output);
      final digest = bb.read('dep:t1') as String;
      final saving = 1 - digest.length / output.length;
      expect(saving, greaterThan(0.8),
          reason: 'digest harus hemat >80% char untuk output 40k');
      // Akses penuh tetap utuh (tidak ada data hilang).
      expect(bb.readFull('dep:t1'), output);
      expect(bb.readSlice('dep:t1', start: 19999, length: 1), 'a');
    });

    test('default off: tidak ada pemotongan (perilaku lama terjaga)', () {
      final bb = Blackboard();
      final output = 'b' * 50000;
      bb.write('dep:t1', output);
      expect(bb.read('dep:t1'), output);
      expect(bb.isTruncated('dep:t1'), isFalse);
    });
  });

  group('gate: prune per tool (docs/52)', () {
    test('kuota per tool memangkas lebih banyak char daripada tanpa kuota',
        () {
      AgentContext ctx({required int searchCount}) {
        final messages = <ChatMessage>[
          const ChatMessage(role: 'user', content: 'kerjakan'),
        ];
        for (var i = 0; i < searchCount; i++) {
          messages.add(
            ChatMessage(
              role: 'assistant',
              content: '',
              toolCalls: [
                ToolCall(id: 'c$i', name: 'search', args: const {}),
              ],
            ),
          );
          messages.add(
            ChatMessage(
              role: 'tool',
              content: 's' * 2000,
              toolCallId: 'c$i',
              name: 'search',
            ),
          );
        }
        return AgentContext(
          messages: messages,
          tools: const [],
          session: Session(id: 's', channel: 'cli', userKey: 'u'),
        );
      }

      final plain = Compactor(maxToolResultChars: 100, keepLastToolResults: 2)
          .pruneToolResults(ctx(searchCount: 6));
      final perTool = Compactor(
        maxToolResultChars: 100,
        keepLastToolResults: 2,
        keepLastPerTool: const {'search': 0},
      ).pruneToolResults(ctx(searchCount: 6));
      final charsOf = (AgentContext c) =>
          c.messages.fold<int>(0, (s, m) => s + m.content.length);
      expect(charsOf(perTool), lessThan(charsOf(plain)),
          reason: 'kuota 0 harus memangkas lebih agresif dari jendela global');
      // Lantai keamanan: hasil tool paling akhir tetap utuh.
      final lastTool =
          perTool.messages.lastWhere((m) => m.role == 'tool').content;
      expect(lastTool, 's' * 2000);
    });
  });

  group('gate: kompresi deskripsi (docs/54)', () {
    test('deskripsi panjang terpangkas bounded, pendek dilewati', () {
      final long =
          'Baca file teks dari workspace. Mendukung path relatif. Batas 1MB.';
      final short = compressDescription(long, 40);
      expect(short.length, lessThanOrEqualTo(40));
      expect(short, 'Baca file teks dari workspace.');
      expect(compressDescription('sudah pendek', 40), 'sudah pendek');
      final spec = ToolSpec(
        name: 'read_file',
        description: long,
        inputSchema: const {'type': 'object', 'properties': {}},
      ).shortened(maxChars: 40);
      expect(spec.name, 'read_file');
      expect(spec.description.length, lessThanOrEqualTo(40));
    });
  });

  group('gate: digest jujur (docs/51)', () {
    test('digest tidak pernah mengklaim teks lengkap', () {
      final bb = Blackboard(maxSlotChars: 500);
      bb.write('s', 'x' * 5000);
      final digest = bb.read('s') as String;
      expect(digest, contains('dipotong'));
      expect(digest, contains('5000'));
      expect(digest, contains('team_slot_read'));
    });
  });
}
