import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

/// LLM palsu deterministik: mengembalikan teks serangan tetap atau NONE,
/// atau menyelesaikan dengan finishReason 'error' sesuai skenario uji.
class _FakeTwinLlm implements LlmProvider {
  _FakeTwinLlm({
    this.response = '1. asumsi tunggal belum diuji',
    this.error = false,
  });

  final String response;
  final bool error;
  int calls = 0;

  @override
  String get id => 'fake-twin';

  @override
  Capabilities get capabilities =>
      const Capabilities(toolCalling: false, streaming: true, maxContext: 8192);

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    calls++;
    if (error) {
      yield const LlmDone(finishReason: 'error');
      return;
    }
    yield LlmTextDelta(response);
    yield const LlmDone(finishReason: 'stop');
  }

  @override
  Future<List<double>> embed(String text) async => const [];
}

ToolContext _ctx() => ToolContext(
      session: Session(id: 's', channel: 'test', userKey: 'u'),
      workspacePath: Directory.systemTemp.path,
    );

void main() {
  group('AdversarialTwinEngine (S12)', () {
    test('serangan sukses: divergence dihitung, verdict lengkap', () async {
      final llm = _FakeTwinLlm(
        response: '1. skema data belum diuji dengan beban nyata',
      );
      final engine = AdversarialTwinEngine(llm: llm);

      final verdict = await engine.attack(
        'Rencana: migrasi tabel users ke skema baru tanpa downtime.',
      );

      expect(verdict.attack, contains('skema data'));
      expect(verdict.divergence, greaterThan(0));
      expect(verdict.divergence, lessThanOrEqualTo(1.0));
      expect(verdict.echoFlag, isFalse);
      expect(engine.callsToday, 1);
      expect(llm.calls, 1);
    });

    test('draft kosong / whitespace \u2192 fail-closed (exception)', () async {
      final engine = AdversarialTwinEngine(llm: _FakeTwinLlm());
      expect(
        () => engine.attack('   '),
        throwsA(isA<AdversarialTwinException>()),
      );
    });

    test('twin menjawab NONE \u2192 fail-closed (tidak menggema draft)', () async {
      final engine = AdversarialTwinEngine(
        llm: _FakeTwinLlm(response: 'NONE'),
      );
      await expectLater(
        engine.attack('draft rencana deploy'),
        throwsA(
          isA<AdversarialTwinException>().having(
            (e) => e.message,
            'message',
            contains('serangan kosong'),
          ),
        ),
      );
    });

    test('LLM error (finishReason error) \u2192 exception jujur', () async {
      final engine = AdversarialTwinEngine(
        llm: _FakeTwinLlm(error: true),
      );
      await expectLater(
        engine.attack('draft rencana deploy'),
        throwsA(isA<AdversarialTwinException>()),
      );
    });

    test('budget harian di-cap dan rollover antar hari', () async {
      var day = '2026-01-15';
      final engine = AdversarialTwinEngine(
        llm: _FakeTwinLlm(),
        config: const AdversarialTwinCfg(maxCallsPerDay: 2),
        dayKey: () => day,
      );

      await engine.attack('draft satu');
      await engine.attack('draft dua');
      expect(engine.callsToday, 2);
      await expectLater(
        engine.attack('draft tiga'),
        throwsA(
          isA<AdversarialTwinException>().having(
            (e) => e.message,
            'message',
            contains('budget'),
          ),
        ),
      );
      expect(engine.callsToday, 2);

      day = '2026-01-16';
      final verdict = await engine.attack('draft hari baru');
      expect(verdict.attack, isNotEmpty);
      expect(engine.callsToday, 1);
    });

    test('draft lebih panjang dari maxDraftChars di-truncate', () async {
      final llm = _FakeTwinLlm();
      final engine = AdversarialTwinEngine(
        llm: llm,
        config: const AdversarialTwinCfg(maxDraftChars: 50),
      );
      await engine.attack('x' * 500);
      final request = llm.calls;
      expect(request, 1);
    });

    test('serangan yang menggema draft panjang \u2192 echoFlag (red flag)',
        () async {
      final echo =
          'Rencana migrasi tabel users ke skema baru tanpa downtime dengan '
          'langkah aman bertahap, verifikasi penuh, dan rollback tersedia '
          'setiap fase untuk menghindari kehilangan data pelanggan lama '
          'beserta seluruh indeks dan tampilan yang bergantung padanya.';
      expect(echo.length, greaterThan(200));
      final engine = AdversarialTwinEngine(llm: _FakeTwinLlm(response: echo));

      final verdict = await engine.attack(echo);
      expect(verdict.divergence, lessThan(0.15));
      expect(verdict.echoFlag, isTrue);
    });
  });

  group('AdversarialTwinTool (S12)', () {
    test('run sukses: content divergence + serangan, event bebas-konten',
        () async {
      final events = EventBus();
      final tool = AdversarialTwinTool(
        AdversarialTwinEngine(llm: _FakeTwinLlm()),
        events,
      );

      final result = await tool.run(
        {'draft': 'Rencana deploy bertahap dengan rollback.'},
        _ctx(),
      );

      expect(result.isError, isFalse);
      expect(result.content, contains('divergence:'));
      expect(result.content, contains('SERANGAN'));

      final twinEvents =
          events.recent().where((e) => e['type'] == 'twin.verdict').toList();
      expect(twinEvents, hasLength(1));
      expect(twinEvents.single['attack_chars'], greaterThan(0));
      expect(twinEvents.single.containsKey('draft'), isFalse);
    });

    test('run dengan echo flag \u2192 content membawa RED FLAG', () async {
      final echo =
          'Rencana migrasi tabel users ke skema baru tanpa downtime dengan '
          'langkah aman bertahap, verifikasi penuh, dan rollback tersedia '
          'setiap fase untuk menghindari kehilangan data pelanggan lama '
          'beserta seluruh indeks dan tampilan yang bergantung padanya.';
      final tool = AdversarialTwinTool(
        AdversarialTwinEngine(llm: _FakeTwinLlm(response: echo)),
        null,
      );

      final result = await tool.run({'draft': echo}, _ctx());
      expect(result.isError, isFalse);
      expect(result.content, contains('RED FLAG'));
    });

    test('run fail-closed: exception twin \u2192 ToolResult isError', () async {
      final tool = AdversarialTwinTool(
        AdversarialTwinEngine(llm: _FakeTwinLlm(response: 'NONE')),
        null,
      );

      final result = await tool.run({'draft': 'draft rencana'}, _ctx());
      expect(result.isError, isTrue);
      expect(result.content, contains('serangan kosong'));
    });

    test('run tanpa draft \u2192 ToolResult isError (draft wajib)', () async {
      final tool = AdversarialTwinTool(
        AdversarialTwinEngine(llm: _FakeTwinLlm()),
        null,
      );

      final result = await tool.run(const {}, _ctx());
      expect(result.isError, isTrue);
      expect(result.content, contains('draft wajib diisi'));
    });

    test('spec: nama tool, schema draft, risk low', () {
      final tool = AdversarialTwinTool(
        AdversarialTwinEngine(llm: _FakeTwinLlm()),
        null,
      );
      expect(tool.spec.name, 'adversarial_twin');
      expect(tool.spec.risk, 'low');
      expect(tool.spec.inputSchema['required'], contains('draft'));
    });
  });
}
