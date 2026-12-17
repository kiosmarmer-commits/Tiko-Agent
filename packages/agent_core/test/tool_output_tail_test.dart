import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

/// docs/115: ekor output tool — [toolOutputTail] memotong hasil tersanitasi
/// ke N karakter terakhir (prefix `…` bila terpotong) dan
/// [ToolCallTrace.toJson] menyertakannya sebagai `output_tail`.
void main() {
  group('toolOutputTail', () {
    test('null dan kosong -> null (fail-open)', () {
      expect(toolOutputTail(null), isNull);
      expect(toolOutputTail(''), isNull);
    });

    test('teks pendek -> utuh tanpa prefix', () {
      expect(toolOutputTail('hasil singkat'), 'hasil singkat');
    });

    test('teks panjang -> karakter terakhir saja + prefix …', () {
      final content = 'a' * 500 + 'TAIL';
      final tail = toolOutputTail(content)!;
      expect(tail.startsWith('…'), isTrue);
      expect(tail.length, toolOutputTailMaxChars + 1);
      expect(tail.endsWith('TAIL'), isTrue);
    });

    test('teks tepat pada batas -> tanpa prefix', () {
      final content = 'x' * toolOutputTailMaxChars;
      final tail = toolOutputTail(content)!;
      expect(tail.startsWith('…'), isFalse);
      expect(tail, content);
    });
  });

  group('ToolCallTrace.outputTail', () {
    test('toJson menyertakan output_tail bila ada', () {
      final trace = ToolCallTrace(
        callId: 'c1',
        name: 'read_file',
        args: const {'path': 'a.txt'},
        isError: false,
        durationMs: 5,
        outputTail: 'isi file',
      );
      final json = trace.toJson();
      expect(json['output_tail'], 'isi file');
    });

    test('toJson tidak menyertakan output_tail bila null', () {
      final trace = ToolCallTrace(
        name: 'datetime',
        args: const {},
        isError: false,
        durationMs: 1,
      );
      expect(trace.toJson().containsKey('output_tail'), isFalse);
    });
  });
}
