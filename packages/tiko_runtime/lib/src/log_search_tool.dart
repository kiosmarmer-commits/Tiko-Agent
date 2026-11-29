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

    final docs = <({String id, String text})>[];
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

    return ToolResult(
      callId: '',
      content: jsonEncode({
        'query': query,
        'source': source,
        'total_docs': docs.length,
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

  Future<void> _collectCost(List<({String id, String text})> docs) async {
    await costLedger.load();
    var i = 0;
    for (final e in costLedger.entries) {
      docs.add((
        id: 'cost:$i',
        text: 'turn cost session ${e.session} channel ${e.channel} user '
            '${e.userKey} model ${e.model} ${e.success ? 'success' : 'failed'} '
            'tokens ${e.tokensUsed} tool_calls ${e.toolCalls} duration_ms '
            '${e.durationMs} cost_usd ${e.costUsd.toStringAsFixed(4)} at '
            '${e.ts.toIso8601String()}',
      ));
      i++;
    }
  }

  void _collectActivity(List<({String id, String text})> docs) {
    for (final r in activityTracker.records) {
      docs.add((
        id: 'activity:${r.session}',
        text: 'session activity ${r.session} channel ${r.channel} turns '
            '${r.turnCount} failed ${r.failedTurns} first_turn_at '
            '${r.firstTurnAt.toIso8601String()} last_turn_at '
            '${r.lastTurnAt.toIso8601String()}',
      ));
    }
  }

  void _collectJobs(List<({String id, String text})> docs) {
    for (final entry in jobOutputs.snapshot.entries) {
      docs.add((
        id: 'job:${entry.key}',
        text: 'job ${entry.key} at ${entry.value.at.toIso8601String()} '
            'output ${entry.value.text}',
      ));
    }
  }

  Future<void> _collectErrors(List<({String id, String text})> docs) async {
    final entries = await errorMemory.entries();
    for (final e in entries) {
      docs.add((
        id: 'error:${e.signature.hashCode.toRadixString(36)}',
        text: 'error signature ${e.signature} cause ${e.cause} fix ${e.fix} '
            'hits ${e.hits} at ${e.createdAt}',
      ));
    }
  }
}
