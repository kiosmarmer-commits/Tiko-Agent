import 'dart:async';

import 'package:agent_core/agent_core.dart';
import 'package:agent_providers/agent_providers.dart';
import 'package:test/test.dart';

/// LLM palsu yang mengembalikan antrean respons berurutan; merekam prompt.
class _ScriptedLlm implements LlmProvider {
  _ScriptedLlm(this.responses);
  final List<String> responses;
  final List<String> prompts = [];

  @override
  String get id => 'scripted-llm';

  @override
  Capabilities get capabilities => const Capabilities();

  @override
  Future<List<double>> embed(String text) async => const [];

  @override
  Stream<LlmEvent> chat(ChatRequest request) async* {
    prompts.add(request.messages.map((m) => m.content).join('\n'));
    final text = responses.elementAt(prompts.length - 1);
    yield LlmTextDelta(text);
  }
}

void main() {
  group('StructuredOutput.extractJson (pola instructor — docs/100)', () {
    test('JSON murni', () {
      expect(StructuredOutput.extractJson('{"a":1}'), {'a': 1});
    });
    test('dengan code fence dan teks di luar objek', () {
      const text = 'Berikut jawabannya:\n```json\n{"a": {"b": "x}y"}}\n```\nSelesai.';
      expect(StructuredOutput.extractJson(text), {
        'a': {
          'b': 'x}y',
        },
      });
    });
    test('brace dalam string tidak menyesatkan pemindai', () {
      const text = 'preface {"t": "}){", "n": 2} tail';
      final json = StructuredOutput.extractJson(text);
      expect(json, {
        't': '}){',
        'n': 2,
      });
    });
    test('tanpa objek / objek tidak seimbang → null', () {
      expect(StructuredOutput.extractJson('tidak ada json'), isNull);
      expect(StructuredOutput.extractJson('{"a": 1'), isNull);
      expect(StructuredOutput.extractJson('[1,2,3]'), isNull);
    });
  });

  group('StructuredOutput.requestJson (siklus perbaikan)', () {
    test('attempt pertama sukses tanpa repair', () async {
      final result = await StructuredOutput.requestJson(
        call: (_) async => '{"ok": true}',
        validate: (_) => null,
      );
      expect(result.json, {'ok': true});
      expect(result.report.attempts, 1);
      expect(result.report.usedRepair, isFalse);
    });

    test('parse gagal → repair hint dikirim → attempt kedua sukses', () async {
      final calls = <String?>[];
      final result = await StructuredOutput.requestJson(
        call: (repairHint) async {
          calls.add(repairHint);
          return calls.length == 1 ? 'bukan json' : '{"ok": 1}';
        },
        validate: (_) => null,
      );
      expect(calls.first, isNull);
      expect(calls.last, isNotNull);
      expect(result.report.attempts, 2);
      expect(result.report.usedRepair, isTrue);
      expect(result.report.errors.single, contains('attempt 1'));
    });

    test('validasi gagal → error eksak masuk repair hint', () async {
      String? hint;
      final result = await StructuredOutput.requestJson(
        call: (repairHint) async {
          hint = repairHint;
          return hint == null ? '{"v": 9}' : '{"v": 5}';
        },
        validate: (json) =>
            json['v'] == 5 ? null : 'v harus 5 (dapat: ${json['v']})',
      );
      expect(result.json, {'v': 5});
      expect(hint, contains('v harus 5'));
    });

    test('habis attempt → StateError berisi semua error (fail-closed)', () async {
      await expectLater(
        StructuredOutput.requestJson(
          call: (_) async => 'bukan json',
          validate: (_) => null,
          maxAttempts: 2,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('attempt 1'), contains('attempt 2')),
          ),
        ),
      );
    });
  });

  group('LlmJsonDecisionProvider — wiring instructor (docs/100)', () {
    Map<String, Question> questions() => {
          'butuh_tool': NoulQuestion(),
          'kompleksitas': ChoiceQuestion(['ringan', 'sedang', 'berat']),
        };

    test('JSON valid langsung → DecisionResult', () async {
      final llm = _ScriptedLlm([
        '{"answers": {"butuh_tool": {"type": "noul", "noul": 0.9, '
            '"confidence": 0.8}, "kompleksitas": {"type": "choice", '
            '"choice": "berat", "confidence": 0.7}}}',
      ]);
      final result = await LlmJsonDecisionProvider(llm).decide('state', questions());
      expect(result.answers['butuh_tool']!.noul, 0.9);
      expect(result.answers['kompleksitas']!.choice, 'berat');
    });

    test('respons ber-pembungkus teks tetap terekstrak', () async {
      final llm = _ScriptedLlm([
        'Jawaban:\n```json\n{"answers": {"butuh_tool": {"type": "noul", '
            '"noul": 0.1}, "kompleksitas": {"type": "choice", "choice": "ringan"}}}\n```',
      ]);
      final result = await LlmJsonDecisionProvider(llm).decide('state', questions());
      expect(result.answers['kompleksitas']!.choice, 'ringan');
    });

    test('choice di luar opsi → repair → attempt kedua benar', () async {
      final llm = _ScriptedLlm([
        '{"answers": {"butuh_tool": {"type": "noul", "noul": 0.5}, '
            '"kompleksitas": {"type": "choice", "choice": "SANGAT BERAT"}}}',
        '{"answers": {"butuh_tool": {"type": "noul", "noul": 0.5}, '
            '"kompleksitas": {"type": "choice", "choice": "berat"}}}',
      ]);
      final result = await LlmJsonDecisionProvider(llm).decide('state', questions());
      expect(result.answers['kompleksitas']!.choice, 'berat');
      expect(llm.prompts.last, contains('harus salah satu dari'));
    });

    test('noul di luar rentang → repair; tetap salah → fail-closed', () async {
      final llm = _ScriptedLlm([
        '{"answers": {"butuh_tool": {"type": "noul", "noul": 7.5}, '
            '"kompleksitas": {"type": "choice", "choice": "ringan"}}}',
        '{"answers": {"butuh_tool": {"type": "noul", "noul": 42}, '
            '"kompleksitas": {"type": "choice", "choice": "ringan"}}}',
      ]);
      await expectLater(
        LlmJsonDecisionProvider(llm).decide('state', questions()),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          allOf(contains('attempt 1'), contains('attempt 2'), contains('0-1')),
        )),
      );
    });

    test('jawaban hilang dilaporkan eksak dalam repair hint', () async {
      final llm = _ScriptedLlm([
        '{"answers": {"butuh_tool": {"type": "noul", "noul": 0.5}}}',
        '{"answers": {"butuh_tool": {"type": "noul", "noul": 0.5}, '
            '"kompleksitas": {"type": "choice", "choice": "ringan"}}}',
      ]);
      final result = await LlmJsonDecisionProvider(llm).decide('state', questions());
      expect(llm.prompts.last, contains('jawaban "kompleksitas" hilang'));
      expect(result.answers.length, 2);
    });

    test('maxAttempts: 1 → perilaku lama (satu attempt, fail-closed)', () async {
      final llm = _ScriptedLlm(['bukan json']);
      await expectLater(
        LlmJsonDecisionProvider(llm, maxAttempts: 1).decide('state', questions()),
        throwsA(isA<StateError>()),
      );
      expect(llm.prompts.length, 1);
    });
  });
}
