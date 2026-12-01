import 'dart:async';

import 'package:agent_core/agent_core.dart';
import 'package:test/test.dart';

ChatMessage msg(String role, String content) =>
    ChatMessage(role: role, content: content);

/// LLM palsu yang mengembalikan output baris `- ` — meniru format distilasi.
class _FakeLlm implements LlmProvider {
  _FakeLlm(this.output, {this.throwOnChat = false});

  final String output;
  final bool throwOnChat;

  @override
  String get id => 'fake';

  @override
  Capabilities get capabilities =>
      const Capabilities(toolCalling: false, vision: false);

  @override
  Future<List<double>> embed(String text) async => const <double>[];

  @override
  Stream<LlmEvent> chat(ChatRequest req) async* {
    if (throwOnChat) throw StateError('provider down');
    yield LlmTextDelta(output);
  }
}

void main() {
  group('DeltaPlaybook parse/render', () {
    test('kosong → playbook kosong', () {
      final pb = DeltaPlaybook.parse(null);
      expect(pb.bullets, isEmpty);
      expect(pb.covered, isEmpty);
      expect(pb.render(), DeltaPlaybook.header);
    });

    test('ringkasan warisan non-playbook → seed satu bullet utuh', () {
      final pb = DeltaPlaybook.parse('Ringkasan lama: user minta fitur X.');
      expect(pb.bullets, hasLength(1));
      expect(pb.bullets.single.text, 'Ringkasan lama: user minta fitur X.');
    });

    test('render → parse roundtrip mempertahankan bullet + covered', () {
      final pb = DeltaPlaybook()
        ..bullets.add(const DeltaBullet(text: 'bullet satu', hash: 'x'))
        ..covered.addAll({'a1b2c3d4', 'e5f6a7b8'});
      final rendered = pb.render();
      expect(rendered, startsWith(DeltaPlaybook.header));
      final reparsed = DeltaPlaybook.parse(rendered);
      expect(reparsed.bullets.map((b) => b.text), ['bullet satu']);
      expect(reparsed.covered, {'a1b2c3d4', 'e5f6a7b8'});
    });

    test('bullet multi-baris diratakan saat render dan roundtrip stabil', () {
      final pb = DeltaPlaybook()
        ..bullets.add(const DeltaBullet(text: 'satu\ndua', hash: 'x'));
      final reparsed = DeltaPlaybook.parse(pb.render());
      expect(reparsed.bullets.single.text, 'satu dua');
    });

    test('baris asing non-bullet diabaikan saat parse', () {
      final pb = DeltaPlaybook.parse('${DeltaPlaybook.header}\n- satu\ndua');
      expect(pb.bullets.single.text, 'satu');
    });

    test('covered menolak token non-hash', () {
      final pb = DeltaPlaybook.parse(
        '${DeltaPlaybook.header}\n[#covered a1b2c3d4 zz injeksi e5f6a7b8]',
      );
      expect(pb.covered, {'a1b2c3d4', 'e5f6a7b8'});
    });
  });

  group('DeltaCompactor.merge', () {
    test('tanpa LLM: fallback heuristik menambah bullet dari pesan unseen',
        () async {
      final c = DeltaCompactor();
      final r = await c.merge(
        existingSummary: null,
        messages: [msg('user', 'hello world'), msg('assistant', 'hi there')],
      );
      expect(r.stats.unseenMessages, 2);
      expect(r.stats.newBullets, 2);
      expect(r.stats.usedLlm, isFalse);
      expect(r.stats.changed, isTrue);
      expect(r.summary, contains('user: hello world'));
    });

    test('dengan LLM: hanya baris "- " valid yang menjadi bullet', () async {
      final c = DeltaCompactor(
        llm: _FakeLlm('- bullet a\n- bullet b\nparagraf liar\n- '),
      );
      final r = await c.merge(
        existingSummary: null,
        messages: [msg('user', 'pesan satu')],
      );
      expect(r.stats.usedLlm, isTrue);
      expect(r.stats.newBullets, 2);
      expect(r.summary, contains('- bullet a'));
      expect(r.summary, contains('- bullet b'));
      expect(r.summary, isNot(contains('paragraf liar')));
    });

    test('bullet lama dipertahankan verbatim (tidak pernah direwrite)',
        () async {
      final c = DeltaCompactor();
      final first = await c.merge(
        existingSummary: null,
        messages: [msg('user', 'fakta penting: angka 42')],
      );
      final oldText =
          DeltaPlaybook.parse(first.summary).bullets.first.text;
      final second = await c.merge(
        existingSummary: first.summary,
        messages: [msg('user', 'pesan baru kedua')],
      );
      final pb = DeltaPlaybook.parse(second.summary);
      expect(pb.bullets.first.text, oldText,
          reason: 'bullet lama harus identik byte-per-byte');
      expect(second.stats.keptBullets, 1);
      expect(second.stats.newBullets, 1);
    });

    test('pesan yang sudah tercakup (hash sama) tidak diproses ulang',
        () async {
      final c = DeltaCompactor();
      final m = msg('user', 'pesan identik');
      final first = await c.merge(existingSummary: null, messages: [m]);
      final second = await c.merge(
        existingSummary: first.summary,
        messages: [m],
      );
      expect(second.stats.unseenMessages, 0);
      expect(second.stats.newBullets, 0);
      expect(second.stats.changed, isFalse);
    });

    test('duplikat bullet (teks sama) didedupe', () async {
      final c = DeltaCompactor(llm: _FakeLlm('- duplikat ini'));
      final first = await c.merge(
        existingSummary: null,
        messages: [msg('user', 'satu')],
      );
      final second = await c.merge(
        existingSummary: first.summary,
        messages: [msg('user', 'dua')],
      );
      expect(second.stats.duplicatesDropped, 1);
      expect(second.stats.newBullets, 0);
    });

    test('evict FIFO saat melewati cap bullet', () async {
      final c = DeltaCompactor(maxBullets: 8);
      var summary = '';
      for (var i = 0; i < 12; i++) {
        final r = await c.merge(
          existingSummary: summary,
          messages: [msg('user', 'pesan unik nomor $i')],
        );
        summary = r.summary;
      }
      final pb = DeltaPlaybook.parse(summary);
      expect(pb.bullets.length, 8);
      expect(summary, isNot(contains('pesan unik nomor 0')),
          reason: 'bullet tertua harus di-evict');
      expect(summary, contains('pesan unik nomor 11'));
    });

    test('kegagalan LLM → fallback heuristik, tidak pernah melempar',
        () async {
      final c = DeltaCompactor(llm: _FakeLlm('', throwOnChat: true));
      final r = await c.merge(
        existingSummary: null,
        messages: [msg('user', 'pesan saat provider down')],
      );
      expect(r.stats.usedLlm, isFalse);
      expect(r.stats.newBullets, 1);
      expect(r.summary, contains('pesan saat provider down'));
    });

    test('pesan kosong/whitespace dilewati', () async {
      final c = DeltaCompactor();
      final r = await c.merge(
        existingSummary: null,
        messages: [msg('user', '   '), msg('user', 'isi nyata')],
      );
      expect(r.stats.unseenMessages, 1);
      expect(r.stats.newBullets, 1);
    });
  });

  test('contentHash deterministik dan 8 hex', () {
    expect(contentHash('abc'), contentHash('abc'));
    expect(contentHash('abc'), isNot(contentHash('abd')));
    expect(RegExp(r'^[0-9a-f]{8}$').hasMatch(contentHash('x')), isTrue);
  });
}
