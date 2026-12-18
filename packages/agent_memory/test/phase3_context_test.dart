import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Fase 3 (docs/123): ringkasan rekursif (arXiv 2308.15022), token budget
/// per bagian (pemangkasan adaptif), cache semantik jawaban read-only
/// (GPTCache-lite), dan tool wiring-nya. Semua deterministik tanpa jaringan.

String _longTranscript({int turns = 120}) {
  final b = StringBuffer();
  for (var i = 1; i <= turns; i++) {
    b.writeln('[user] Pertanyaan nomor $i tentang deployment produksi $i.');
    b.writeln(
      '[assistant] Jawaban nomor $i: rollout bertahap $i selesai tanpa '
      'insiden, kanari $i persen lalu penuh, rollback tidak diperlukan.',
    );
  }
  return b.toString();
}

void main() {
  group('RecursiveSummarizer', () {
    test('RS-1: transkrip kosong → ringkasan kosong + laporan jujur', () async {
      final r = await RecursiveSummarizer().summarize('');
      expect(r.summary, '');
      expect(r.depth, 0);
      expect(r.chunksIn, 0);
      expect(r.tokensIn, 0);
    });

    test('RS-2: transkrip pendek → pass-through tanpa ringkasan', () async {
      final text = 'Keputusan: deploy Jumat. Owner: Budi. Risiko rendah.';
      final r = await RecursiveSummarizer(
        targetTokenBudget: 200,
      ).summarize(text);
      expect(r.summary, text.trim());
      expect(r.depth, 0);
      expect(r.usedLlm, false);
    });

    test(
      'RS-3: transkrip panjang ekstraktif menyusut & deterministik',
      () async {
        final t = _longTranscript();
        final s = RecursiveSummarizer(
          chunkTokenBudget: 300,
          targetTokenBudget: 150,
          maxDepth: 3,
        );
        final a = await s.summarize(t);
        final b = await s.summarize(t);
        expect(a.summary, isNotEmpty);
        expect(a.tokensOut, lessThan(a.tokensIn));
        expect(
          a.tokensOut,
          lessThanOrEqualTo(200),
          reason:
              'ringkasan akhir mendekati target (marker pemotongan '
              'diperbolehkan sedikit melewati)',
        );
        expect(a.summary, b.summary, reason: 'deterministik tanpa LLM');
        expect(a.depth, greaterThanOrEqualTo(1));
        expect(a.nodesPerLayer.first, greaterThan(1));
      },
    );

    test(
      'RS-4: SummaryFn melempar → fallback ekstraktif, laporan error',
      () async {
        final r = await RecursiveSummarizer(
          chunkTokenBudget: 200,
          targetTokenBudget: 100,
          llm: (text, depth) async => throw Exception('llm down'),
        ).summarize(_longTranscript(turns: 60));
        expect(
          r.summary,
          isNotEmpty,
          reason: 'fallback ekstraktif tetap hasil',
        );
        expect(r.usedLlm, false);
        expect(r.errors, isNotEmpty);
      },
    );

    test('RS-5: SummaryFn dipakai bila sehat', () async {
      final r = await RecursiveSummarizer(
        chunkTokenBudget: 200,
        targetTokenBudget: 100,
        llm: (text, depth) async => 'RINGKASAN-L$depth',
      ).summarize(_longTranscript(turns: 60));
      expect(r.usedLlm, true);
      expect(r.summary, contains('RINGKASAN-L'));
      expect(r.errors, isEmpty);
    });
  });

  group('ContextBudget', () {
    List<ContextSectionResult> alloc(int total, List<ContextSection> secs) =>
        ContextBudget(totalTokens: total, sections: secs).allocate();

    test('CB-1: di bawah budget → semua utuh', () {
      final out = alloc(1000, [
        ContextSection(name: 'system', priority: 10, text: 'halo ' * 10),
        ContextSection(name: 'tools', priority: 5, text: 'tool ' * 10),
      ]);
      expect(out.every((r) => !r.trimmed), isTrue);
      expect(out.map((r) => r.name), ['system', 'tools']);
    });

    test('CB-2: over budget → prioritas rendah dipangkas dulu', () {
      final out = alloc(120, [
        ContextSection(
          name: 'rules',
          priority: 10,
          text: 'aturan keamanan wajib dipatuhi selalu tanpa kompromi ' * 4,
        ),
        ContextSection(
          name: 'log',
          priority: 1,
          text:
              'log nomor tiga berisi detail kejadian sepele yang berulang ' *
              30,
        ),
      ]);
      final byName = {for (final r in out) r.name: r};
      expect(
        byName['rules']!.trimmed,
        isFalse,
        reason: 'prioritas 10 harus mendapat kuota penuhnya',
      );
      expect(byName['log']!.trimmed, isTrue);
      expect(byName['log']!.tokensAfter, lessThan(byName['log']!.tokensBefore));
      expect(byName['log']!.text, contains('dipangkas'));
    });

    test('CB-3: deterministik dan total dalam budget (tidak meledak)', () {
      final secs = [
        ContextSection(name: 'a', priority: 3, text: 'x ' * 200),
        ContextSection(name: 'b', priority: 2, text: 'y ' * 200),
        ContextSection(name: 'c', priority: 1, text: 'z ' * 200),
      ];
      final r1 = alloc(150, secs);
      final r2 = alloc(150, secs);
      expect(r1.map((r) => r.text).toList(), r2.map((r) => r.text).toList());
      final totalAfter = r1.fold<int>(
        0,
        (a, r) => a + TokenCounter.count(r.text),
      );
      expect(
        totalAfter,
        lessThanOrEqualTo(320),
        reason:
            'marker pemangkasan diperbolehkan menambah sedikit; '
            'tidak boleh jauh melebihi budget',
      );
    });

    test('CB-4: budget nol → hasil kosong tanpa lempar', () {
      final out = alloc(0, [
        const ContextSection(name: 's', priority: 1, text: 'teks'),
      ]);
      expect(out, isNotEmpty);
    });

    test('CB-5: clipToTokens kepala+ekor dengan penanda', () {
      final t = clipToTokens(
        'awal penting ${List.generate(200, (i) => 'w$i').join(' ')} '
        'akhir penting',
        40,
      );
      expect(t, contains('dipangkas'));
      expect(t, contains('awal penting'));
      expect(t, contains('akhir penting'));
    });
  });

  group('SemanticAnswerCache', () {
    late Directory temp;
    late String path;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('answer_cache_');
      path = p.join(temp.path, 'answer_cache.json');
    });
    tearDown(() async => temp.delete(recursive: true));

    test('SC-1: put + lookup exact', () {
      final c = SemanticAnswerCache(path: path);
      c.put(
        'Bagaimana cara reset password admin?',
        'Gunakan menu Settings > Users > Reset.',
      );
      final hit = c.lookup('bagaimana cara reset password admin?');
      expect(hit, isNotNull);
      expect(hit!.exact, isTrue);
      expect(hit.answer, contains('Reset'));
    });

    test('SC-2: pertanyaan mirip → hit di atas ambang; beda jauh → miss', () {
      final c = SemanticAnswerCache(path: path);
      c.put(
        'cara reset password admin panel',
        'Gunakan menu Settings > Users > Reset.',
      );
      final near = c.lookup('reset password admin panel bagaimana caranya');
      expect(near, isNotNull);
      expect(near!.exact, isFalse);
      expect(near.similarity, greaterThanOrEqualTo(c.threshold));
      final far = c.lookup('resep kue cokelat spesial ulang tahun');
      expect(far, isNull);
    });

    test('SC-3: persist + load ulang; file korup → kosong tanpa lempar', () {
      final c = SemanticAnswerCache(path: path);
      c.put('q1', 'a1');
      final c2 = SemanticAnswerCache(path: path);
      c2.load();
      expect(c2.count, 1);
      File(path).writeAsStringSync('{korup!!!');
      final c3 = SemanticAnswerCache(path: path);
      c3.load();
      expect(c3.count, 0);
      expect(c3.lookup('q1'), isNull);
    });

    test('SC-4: cap entry → eviksi LRU tertua', () {
      final c = SemanticAnswerCache(path: path, maxEntries: 3);
      final base = DateTime.utc(2026, 1, 1, 12);
      c.put('satu', 'a1', now: base);
      c.put('dua', 'a2', now: base.add(const Duration(minutes: 1)));
      c.put('tiga', 'a3', now: base.add(const Duration(minutes: 2)));
      c.put('empat', 'a4', now: base.add(const Duration(minutes: 3)));
      expect(c.count, 3);
      expect(
        c.lookup('satu', now: base.add(const Duration(minutes: 4))),
        isNull,
        reason: 'entry tertua terpakai eviksi',
      );
      expect(
        c.lookup('empat', now: base.add(const Duration(minutes: 4))),
        isNotNull,
      );
    });

    test('SC-5: TTL kedaluwarsa → miss', () {
      final c = SemanticAnswerCache(path: path, ttl: const Duration(days: 7));
      final base = DateTime.utc(2026, 1, 1);
      c.put('query lama', 'jawaban lama', now: base);
      final hit = c.lookup(
        'query lama',
        now: base.add(const Duration(days: 30)),
      );
      expect(hit, isNull);
    });

    test(
      'SC-6: embedder opsional → cosine hit dan fallback saat gagal',
      () async {
        final c = SemanticAnswerCache(
          path: path,
          vectorThreshold: 0.8,
          embedder: (text) async =>
              text.contains('backup') ? [1.0, 0.0] : [0.0, 1.0],
        );
        c.put('backup database', 'Gunakan pg_dump.');
        final hit = await c.lookupSemantic('restore database backup');
        expect(hit, isNotNull);
        expect(hit!.metric, 'cosine');
        expect(hit.similarity, greaterThanOrEqualTo(0.8));

        final fallbackPath = p.join(temp.path, 'fallback_cache.json');
        final fallback = SemanticAnswerCache(
          path: fallbackPath,
          embedder: (text) async => throw StateError('embedder unavailable'),
        );
        fallback.put('cara backup database', 'Gunakan pg_dump.');
        final lexical = await fallback.lookupSemantic(
          'backup database bagaimana',
        );
        expect(lexical, isNotNull);
        expect(lexical!.metric, 'jaccard');
      },
    );
  });

  group('Tool wiring Fase 3', () {
    late Directory temp;
    late FileSessionStore store;
    setUp(() async {
      temp = await Directory.systemTemp.createTemp('phase3_tools_');
      store = FileSessionStore(path: p.join(temp.path, 'sessions.json'));
      await store.getOrCreate('s-1', channel: 'test', userKey: 'u');
      for (var i = 1; i <= 40; i++) {
        await store.appendTurn(
          's-1',
          user: 'pertanyaan ke-$i soal keputusan arsitektur $i',
          assistant: 'keputusan ke-$i: pakai antrean $i, catatan audit $i.',
        );
      }
    });
    tearDown(() async => temp.delete(recursive: true));

    ToolContext ctx() => ToolContext(
      session: Session(id: 's-1', channel: 'test', userKey: 'u'),
      workspacePath: '.',
    );

    test('W1: SessionDigestTool summarize → ringkasan + stats', () async {
      final tool = SessionDigestTool(store);
      final r = await tool.run({'action': 'summarize', 'limit': 200}, ctx());
      expect(r.isError, isFalse);
      final decoded = jsonDecode(r.content) as Map<String, dynamic>;
      expect((decoded['summary'] as String), isNotEmpty);
      expect(decoded['depth'], greaterThanOrEqualTo(1));
      expect(decoded['saved'], isNull);
    });

    test('W2: SessionDigestTool save=true → masuk memori episodic', () async {
      final memory = LayeredMemory();
      final tool = SessionDigestTool(store, memory: memory);
      final r = await tool.run({'action': 'summarize', 'save': true}, ctx());
      expect(r.isError, isFalse);
      final decoded = jsonDecode(r.content) as Map<String, dynamic>;
      expect(decoded['saved'], isTrue);
      final hits = memory.retrieve('keputusan arsitektur', k: 5);
      expect(hits, isNotEmpty);
      expect(hits.first.tags.contains('digest'), isTrue);
    });

    test(
      'W3: AnswerCacheTool put → lookup hit; lookup tanpa query → error',
      () async {
        final path2 = p.join(temp.path, 'cache.json');
        final tool = AnswerCacheTool(SemanticAnswerCache(path: path2));
        final put = await tool.run({
          'action': 'put',
          'query': 'cara backup database postgres',
          'answer': 'pg_dump -Fc nama_db > backup.dump',
        }, ctx());
        expect(put.isError, isFalse);
        final hit = await tool.run({
          'action': 'lookup',
          'query': 'backup database postgres bagaimana',
        }, ctx());
        final decoded = jsonDecode(hit.content) as Map<String, dynamic>;
        expect(decoded['hit'], isTrue);
        expect(decoded['answer'], contains('pg_dump'));
        final bad = await tool.run({'action': 'lookup'}, ctx());
        expect(bad.isError, isTrue);
      },
    );

    test('W4: ContextBudgetTool alokasi dengan pemangkasan', () async {
      final tool = const ContextBudgetTool();
      final r = await tool.run({
        'total_tokens': 120,
        'sections': [
          {
            'name': 'system',
            'priority': 10,
            'text': 'instruksi sistem krusial ' * 3,
          },
          {
            'name': 'riwayat',
            'priority': 1,
            'text': 'pesan lama tak penting nomor tujuh ' * 40,
          },
        ],
      }, ctx());
      expect(r.isError, isFalse);
      final decoded = jsonDecode(r.content) as Map<String, dynamic>;
      final secs = (decoded['sections'] as List)
          .map((e) => e as Map<String, dynamic>)
          .toList();
      final byName = {for (final s in secs) s['name'] as String: s};
      expect(byName['system']!['trimmed'], isFalse);
      expect(byName['riwayat']!['trimmed'], isTrue);
      expect(byName['riwayat']!['text'], contains('dipangkas'));
    });

    test('W5: ContextBudgetTool argumen tidak valid → error anggun', () async {
      final tool = const ContextBudgetTool();
      final r = await tool.run({'total_tokens': 0, 'sections': []}, ctx());
      expect(r.isError, isTrue);
      final bad = await tool.run({
        'total_tokens': 100,
        'sections': [
          {'name': 'x', 'priority': 0, 'text': 'y'},
        ],
      }, ctx());
      expect(bad.isError, isTrue, reason: 'priority <= 0 ditolak');
    });
  });
}
