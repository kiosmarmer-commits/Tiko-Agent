import 'dart:convert';

import 'package:agent_core/agent_core.dart';

import 'context_budget.dart';
import 'file_session_store.dart';
import 'memory_layers.dart';
import 'recursive_summary.dart';
import 'semantic_cache.dart';

/// Fase 3 — tool `session_digest`: ringkasan rekursif sejarah sesi panjang
/// (arXiv 2308.15022). Model dapat meringkas bagian sejarah yang sudah luar
/// window kerja (miskomunikasi page_in terjadi bila pertanyaan lintas tema)
/// dan menyimpan digest ke memori episodic untuk retrieval berikutnya.
class SessionDigestTool implements Tool {
  SessionDigestTool(this._store, {LayeredMemory? memory}) : _memory = memory;

  final FileSessionStore _store;
  final LayeredMemory? _memory;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'session_digest',
    description:
        'Ringkasan rekursif sejarah sesi (hierarkis, tahan transkrip '
        'panjang). summarize meringkas N pesan terakhir; hasil dapat '
        'disimpan ke memori episodic (save=true) agar dapat di-retrieval '
        'nanti. Gunakan saat sejarah panjang dan butuh inti patokan '
        'keputusan/tanpa kehilangan detail penting.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['summarize'],
        },
        'limit': {
          'type': 'integer',
          'description': 'Jumlah pesan terakhir (default 120, maks 500)',
        },
        'save': {
          'type': 'boolean',
          'description': 'Simpan digest ke memori episodic (default false)',
        },
      },
      'required': ['action'],
    },
    risk: 'low',
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = '${args['action'] ?? ''}';
    if (action != 'summarize') {
      return const ToolResult(
        callId: '',
        content: 'aksi tidak dikenal; gunakan summarize',
        isError: true,
      );
    }
    final limit = ((args['limit'] as num?)?.toInt() ?? 120).clamp(1, 500);
    try {
      final msgs = await _store.recent(ctx.session.id, limit: limit);
      if (msgs.isEmpty) {
        return const ToolResult(callId: '', content: '(sejarah kosong)');
      }
      final transcript = [
        for (final m in msgs) '[${m.role}] ${m.content}',
      ].join('\n');
      final report = await RecursiveSummarizer().summarize(transcript);
      final out = <String, dynamic>{
        'summary': report.summary,
        'depth': report.depth,
        'chunks_in': report.chunksIn,
        'tokens_in': report.tokensIn,
        'tokens_out': report.tokensOut,
        'used_llm': report.usedLlm,
      };
      final save = args['save'] == true;
      if (save) {
        final memory = _memory;
        if (memory == null) {
          out['saved'] = false;
          out['save_error'] = 'memori berlapis tidak tersedia';
        } else {
          memory.add(
            MemoryLayerType.episodic,
            '[digest sesi ${ctx.session.id}]\n${report.summary}',
            importance: 0.6,
            tags: ['digest', 'session:${ctx.session.id}'],
            ownerKey: ctx.session.userKey,
            sourceSession: ctx.session.id,
          );
          out['saved'] = true;
        }
      }
      return ToolResult(
        callId: '',
        content: const JsonEncoder.withIndent('  ').convert(out),
      );
    } catch (e) {
      return ToolResult(
        callId: '',
        content: 'ringkasan sesi gagal: $e',
        isError: true,
      );
    }
  }
}

/// Fase 3 — tool `answer_cache`: cache semantik jawaban read-only ala
/// GPTCache. lookup mencari jawaban ter-cache atas pertanyaan cukup mirip
/// (exact atau Jaccard ≥ ambang); put menyimpan jawaban eksplisit. Hit
/// selalu ditandai jawaban cache — verifikasi bila konteks berubah.
class AnswerCacheTool implements Tool {
  AnswerCacheTool(this._cache);

  final SemanticAnswerCache _cache;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'answer_cache',
    description:
        'Cache semantik jawaban: lookup mencari jawaban ter-cache atas '
        'pertanyaan mirip (hemat waktu untuk pertanyaan berulang); put '
        'menyimpan jawaban penting ke cache; stats menampilkan isi. '
        'Hasil lookup adalah JAWABAN CACHE — verifikasi ulang bila '
        'konteks atau data di baliknya berubah.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['lookup', 'put', 'stats', 'clear'],
        },
        'query': {'type': 'string'},
        'answer': {'type': 'string'},
        'tags': {
          'type': 'array',
          'items': {'type': 'string'},
        },
      },
      'required': ['action'],
    },
    risk: 'low',
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = '${args['action'] ?? ''}';
    switch (action) {
      case 'lookup':
        final query = (args['query'] as String?)?.trim() ?? '';
        if (query.isEmpty) {
          return const ToolResult(
            callId: '',
            content: 'query wajib untuk lookup',
            isError: true,
          );
        }
        final hit = await _cache.lookupSemantic(query);
        if (hit == null) {
          return const ToolResult(callId: '', content: '(cache miss)');
        }
        return ToolResult(
          callId: '',
          content: const JsonEncoder.withIndent('  ').convert({
            'hit': true,
            'exact': hit.exact,
            'similarity': hit.similarity,
            'metric': hit.metric,
            'cached_query': hit.query,
            'answer': hit.answer,
            'note': 'jawaban cache — verifikasi bila konteks berubah',
          }),
        );
      case 'put':
        final query = (args['query'] as String?)?.trim() ?? '';
        final answer = (args['answer'] as String?)?.trim() ?? '';
        if (query.isEmpty || answer.isEmpty) {
          return const ToolResult(
            callId: '',
            content: 'query dan answer wajib untuk put',
            isError: true,
          );
        }
        _cache.put(
          query,
          answer,
          tags: [
            'session:${ctx.session.id}',
            if (args['tags'] is List)
              for (final t in args['tags'] as List) '$t',
          ],
        );
        return ToolResult(
          callId: '',
          content: 'jawaban tersimpan di cache (${_cache.count} entry)',
        );
      case 'stats':
        return ToolResult(
          callId: '',
          content: const JsonEncoder.withIndent('  ').convert(_cache.stats()),
        );
      case 'clear':
        _cache.clear();
        return const ToolResult(callId: '', content: 'cache dibersihkan');
      default:
        return const ToolResult(
          callId: '',
          content: 'aksi tidak dikenal; gunakan lookup|put|stats|clear',
          isError: true,
        );
    }
  }
}

/// Fase 3 — tool `context_budget`: alokasi token per bagian prompt dengan
/// prioritas + pemangkasan adaptif deterministik. Model/driver memasukkan
/// daftar bagian dan total budget; hasilnya teks per bagian yang sudah
/// dipangkas sesuai kuota (kepala+ekor, penanda pemangkasan eksplisit).
class ContextBudgetTool implements Tool {
  const ContextBudgetTool();

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'context_budget',
    description:
        'Alokasi token per bagian prompt (prioritas + pemangkasan '
        'adaptif). Berikan sections (name, priority, text) dan '
        'total_tokens; hasil: teks per bagian sesuai kuota, bagian '
        'prioritas rendah dipangkas dulu tanpa merusak prioritas tinggi.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'total_tokens': {'type': 'integer'},
        'sections': {
          'type': 'array',
          'items': {
            'type': 'object',
            'properties': {
              'name': {'type': 'string'},
              'priority': {'type': 'integer'},
              'text': {'type': 'string'},
              'compression_floor': {'type': 'number'},
            },
            'required': ['name', 'priority', 'text'],
          },
        },
      },
      'required': ['total_tokens', 'sections'],
    },
    risk: 'low',
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final total = (args['total_tokens'] as num?)?.toInt() ?? 0;
    final raw = args['sections'];
    if (total <= 0 || raw is! List || raw.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'total_tokens (>0) dan sections (non-kosong) wajib',
        isError: true,
      );
    }
    final sections = <ContextSection>[];
    for (final item in raw) {
      if (item is! Map<String, dynamic>) continue;
      final name = '${item['name'] ?? ''}';
      final text = '${item['text'] ?? ''}';
      final priority = (item['priority'] as num?)?.toInt() ?? 1;
      if (name.isEmpty || priority <= 0) continue;
      final floor = (item['compression_floor'] as num?)?.toDouble() ?? 0.25;
      try {
        sections.add(
          ContextSection(
            name: name,
            priority: priority,
            text: text,
            compressionFloor: floor.clamp(0.05, 1.0),
          ),
        );
      } catch (_) {
        // bagian tidak valid dilewati — sisa tetap dialokasikan.
      }
    }
    if (sections.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'tidak ada section valid (butuh name, priority>0, text)',
        isError: true,
      );
    }
    final results = ContextBudget(
      totalTokens: total,
      sections: sections,
    ).allocate();
    return ToolResult(
      callId: '',
      content: const JsonEncoder.withIndent('  ').convert({
        'total_tokens': total,
        'sections': [
          for (final r in results) {...r.toJson(), 'text': r.text},
        ],
      }),
    );
  }
}
