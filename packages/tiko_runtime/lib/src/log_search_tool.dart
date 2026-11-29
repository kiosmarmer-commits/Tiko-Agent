// R13 (docs/22 referensi pencarian) — log_search: pencarian BM25 atas
// log observability (cost ledger, activity tracker, output job terakhir,
// error memory) supaya LLM dapat mengambil bukti operational via tool,
// bukan membaca file JSONL mentah. Read-only, tanpa API key, fail-soft.

part of 'tiko_runtime.dart';

/// `log_search` — BM25 full-text atas empat sumber observability lokal.
/// Dokumen dibangun ulang per query (ledger terbatas dan sudah dimuat di
/// memori) sehingga tidak ada indeks persisten tambahan yang perlu
/// dijaga konsistensinya.
class LogSearchTool implements Tool {
  LogSearchTool({
    required this.costLedger,
    required this.activityTracker,
    required this.jobOutputs,
    required this.errorMemory,
  });

  final CostLedger costLedger;
  final ActivityTracker activityTracker;
  final JobOutputStore jobOutputs;
  final ErrorMemoryStore errorMemory;

  static const _sources = {'all', 'cost', 'activity', 'job', 'error'};

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'log_search',
        description:
            'Cari full-text (BM25) di log observability lokal: catatan turn '
            'biaya/token, aktivitas sesi, output job terakhir, dan error '
            'memory. Untuk pertanyaan seperti "kapan job X gagal", "sesi '
            'mana paling boros token", atau "error yang mirip dengan ini". '
            'Read-only, tanpa API key.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'query': {
              'type': 'string',
              'description': 'Kata kunci pencarian (mis. "timeout deploy").',
            },
            'source': {
              'type': 'string',
              'description':
                  'all | cost | activity | job | error (default all).',
            },
            'k': {
              'type': 'integer',
              'description': 'Jumlah hasil 1-50 (default 8).',
            },
            'group': {
              'type': 'string',
              'description':
                  '"templates" = kelompokkan hasil menurut template pesan '
                  '(angka/waktu/id dinormalkan) beserta jumlah kemunculan; '
                  'lainnya/absen = hasil flat (default).',
            },
            'last': {
              'type': 'string',
              'description':
                  'Hanya entri dalam rentang waktu terakhir, mis. "30m", '
                  '"12h", "7d", "30d" (default: tanpa batas).',
            },
            'since': {
              'type': 'string',
              'description':
                  'Hanya entri pada/atau setelah waktu ini (ISO 8601, '
                  'mis. "2026-12-01T00:00:00Z").',
            },
            'until': {
              'type': 'string',
              'description':
                  'Hanya entri sebelum waktu ini (ISO 8601).',
            },
          },
          'required': ['query'],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final query = (args['query'] as String?)?.trim() ?? '';
    if (query.isEmpty) {
      return const ToolResult(
        callId: '',
        content: '{"error":"query kosong"}',
        isError: true,
      );
    }
    final sourceRaw =
        (args['source'] as String?)?.trim().toLowerCase() ?? 'all';
    final source = _sources.contains(sourceRaw) ? sourceRaw : 'all';
    final k = ((args['k'] as num?)?.toInt() ?? 8).clamp(1, 50);

    // R13 lanjutan — filter waktu: `last` (relatif, mis. 24h) atau
    // `since`/`until` (ISO 8601 absolut). Keduanya opsional dan bisa
    // digabung; entri tanpa timestamp lolos hanya bila tak ada filter.
    DateTime? since;
    try {
      final lastRaw = (args['last'] as String?)?.trim().toLowerCase() ?? '';
      if (lastRaw.isNotEmpty) {
        final m = RegExp(r'^(\d+)\s*([mhd])$').firstMatch(lastRaw);
        if (m == null) {
          return const ToolResult(
            callId: '',
            content: '{"error":"last harus format <angka><m|h|d>, mis. 24h"}',
            isError: true,
          );
        }
        final n = int.parse(m.group(1)!);
        final unit = m.group(2)!;
        final dur = switch (unit) {
          'm' => Duration(minutes: n),
          'h' => Duration(hours: n),
          _ => Duration(days: n),
        };
        since = DateTime.now().toUtc().subtract(dur);
      }
      final sinceRaw = (args['since'] as String?)?.trim() ?? '';
      if (sinceRaw.isNotEmpty) {
        final parsed = DateTime.tryParse(sinceRaw)?.toUtc();
        if (parsed == null) {
          return const ToolResult(
            callId: '',
            content: '{"error":"since bukan ISO 8601 valid"}',
            isError: true,
          );
        }
        since = parsed.isAfter(since ?? DateTime.utc(0)) ? parsed : since;
      }
    } catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'error': 'filter waktu tidak valid: $e'}),
        isError: true,
      );
    }
    DateTime? until;
    final untilRaw = (args['until'] as String?)?.trim() ?? '';
    if (untilRaw.isNotEmpty) {
      until = DateTime.tryParse(untilRaw)?.toUtc();
      if (until == null) {
        return const ToolResult(
          callId: '',
          content: '{"error":"until bukan ISO 8601 valid"}',
          isError: true,
        );
      }
    }

    final docs = <({String id, String text, DateTime? at})>[];
    try {
      if (source == 'all' || source == 'cost') {
        await _collectCost(docs);
      }
      if (source == 'all' || source == 'activity') {
        _collectActivity(docs);
      }
      if (source == 'all' || source == 'job') {
        _collectJobs(docs);
      }
      if (source == 'all' || source == 'error') {
        await _collectErrors(docs);
      }
    } catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'error': 'gagal memuat log: $e'}),
        isError: true,
      );
    }
    final totalBeforeFilter = docs.length;
    if (since != null || until != null) {
      docs.removeWhere((d) {
        final at = d.at;
        if (at == null) return true;
        if (since != null && at.isBefore(since)) return true;
        if (until != null && !at.isBefore(until)) return true;
        return false;
      });
    }

    if (docs.isEmpty) {
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'query': query,
          'source': source,
          'total_docs': 0,
          'results': <dynamic>[],
          'note': 'Log observability masih kosong.',
        }),
      );
    }

    // FtsIndex dipakai in-memory saja: path hanya formalitas (load/save
    // tidak dipanggil) sehingga tidak ada file indeks tambahan di disk.
    final fts = FtsIndex(p.join(
      Directory.systemTemp.path,
      'tiko_log_search_unused_fts.json',
    ));
    for (final d in docs) {
      fts.upsert(d.id, d.text);
    }
    final hits = fts.search(query, k: k);

    // R13c — template clustering ringan (ala Drain-lite): normalisasi
    // angka/UUID/timestamp jadi placeholder, lalu kelompokkan. Membantu
    // LLM melihat pola berulang tanpa membaca semua baris.
    if ((args['group'] as String?)?.trim().toLowerCase() == 'templates') {
      final clusters = <String, ({int count, String id, String sample})>{};
      for (final h in fts.search(query, k: 200)) {
        final tpl = _templateOf(h.text);
        final cur = clusters[tpl];
        clusters[tpl] = cur == null
            ? (count: 1, id: h.id, sample: h.text)
            : (count: cur.count + 1, id: cur.id, sample: cur.sample);
      }
      final ordered = clusters.entries.toList()
        ..sort((a, b) {
          final byCount = b.value.count.compareTo(a.value.count);
          if (byCount != 0) return byCount;
          return a.key.compareTo(b.key);
        });
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'query': query,
          'source': source,
          'group': 'templates',
          'clusters': [
            for (final e in ordered.take(20))
              {
                'template': e.key,
                'count': e.value.count,
                'example_id': e.value.id,
                'example_text': e.value.sample,
              },
          ],
        }),
      );
    }

    return ToolResult(
      callId: '',
      content: jsonEncode({
        'query': query,
        'source': source,
        'total_docs': docs.length,
        'total_before_time_filter': totalBeforeFilter,
        'results': [
          for (final h in hits)
            {
              'id': h.id,
              'score': double.parse(h.score.toStringAsFixed(4)),
              'text': h.text,
            },
        ],
      }),
    );
  }

  /// R13c — template pesan: angka → `<n>`, ISO 8601 → `<ts>`, UUID/HEX → `<id>`;
  /// sisanya dilipat spasi. Deterministik.
  static String _templateOf(String text) {
    var s = text;
    s = s.replaceAll(
        RegExp(r'[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z?'), '<ts>');
    s = s.replaceAll(
        RegExp(r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'),
        '<id>');
    s = s.replaceAll(RegExp(r'\b[0-9a-fA-F]{8,}\b'), '<id>');
    s = s.replaceAll(RegExp(r'\d+(\.\d+)?'), '<n>');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  Future<void> _collectCost(List<({String id, String text, DateTime? at})> docs) async {
    await costLedger.load();
    var i = 0;
    for (final e in costLedger.entries) {
      docs.add((
        id: 'cost:$i',
        at: e.ts,
        text: 'turn cost session ${e.session} channel ${e.channel} user '
            '${e.userKey} model ${e.model} ${e.success ? 'success' : 'failed'} '
            'tokens ${e.tokensUsed} tool_calls ${e.toolCalls} duration_ms '
            '${e.durationMs} cost_usd ${e.costUsd.toStringAsFixed(4)} at '
            '${e.ts.toIso8601String()}',
      ));
      i++;
    }
  }

  void _collectActivity(List<({String id, String text, DateTime? at})> docs) {
    for (final r in activityTracker.records) {
      docs.add((
        id: 'activity:${r.session}',
        at: r.lastTurnAt,
        text: 'session activity ${r.session} channel ${r.channel} turns '
            '${r.turnCount} failed ${r.failedTurns} first_turn_at '
            '${r.firstTurnAt.toIso8601String()} last_turn_at '
            '${r.lastTurnAt.toIso8601String()}',
      ));
    }
  }

  void _collectJobs(List<({String id, String text, DateTime? at})> docs) {
    for (final entry in jobOutputs.snapshot.entries) {
      docs.add((
        id: 'job:${entry.key}',
        at: entry.value.at,
        text: 'job ${entry.key} at ${entry.value.at.toIso8601String()} '
            'output ${entry.value.text}',
      ));
    }
  }

  Future<void> _collectErrors(List<({String id, String text, DateTime? at})> docs) async {
    final entries = await errorMemory.entries();
    for (final e in entries) {
      docs.add((
        id: 'error:${e.signature.hashCode.toRadixString(36)}',
        at: DateTime.tryParse(e.createdAt)?.toUtc(),
        text: 'error signature ${e.signature} cause ${e.cause} fix ${e.fix} '
            'hits ${e.hits} at ${e.createdAt}',
      ));
    }
  }
}
