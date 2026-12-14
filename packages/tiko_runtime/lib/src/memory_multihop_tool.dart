/// docs/79 — tool `memory_multihop`: retrieval **multi-hop** di atas fakta
/// memori lewat graf entitas ala HippoRAG (F29, arXiv 2405.14831) —
/// modul [EntityGraphMemory] sudah ada sejak docs/70; ini wiring host-nya.
///
/// Pertanyaan yang tidak berbagi kata dengan fakta target tetap terjawab
/// bila tersambung lewat entitas perantara ("di mana Alice bekerja?" →
/// Alice → Acme → Paris) — yang tidak mungkin bagi FTS/vektor murni.
///
/// Kontrak (fail-closed, konsisten docs/70 §3):
/// - Opt-in: hanya terdaftar bila `agent.memory_multihop: true` (default
///   off). Deterministik, tanpa LLM, tanpa jaringan.
/// - Sumber kebenaran = provider fakta runtime (fakta aktif saja); graf di
///   [graphPath] hanyalah indeks turunan. Fakta yang sudah dihapus dari
///   memori tetap bisa tersisa di indeks (idempoten per id) tetapi **tidak
///   pernah** dikembalikan — search memfilter terhadap peta fakta aktif.
/// - Query tanpa entitas cocok → hasil kosong (tidak pernah menebak).
/// - Persist atomik best-effort; kegagalan disk tidak menggagalkan search.
library;
import 'dart:convert';

import 'package:agent_core/agent_core.dart';
import 'package:agent_memory/agent_memory.dart';

class MemoryMultiHopTool extends Tool {
  MemoryMultiHopTool({
    required this.factsProvider,
    required this.graphPath,
    this.onEvent,
  });

  /// Fakta aktif dari layer memori runtime (state == active + bi-temporal
  /// valid). Sumber kebenaran; graf hanya indeks turunan.
  final Future<List<Fact>> Function() factsProvider;

  /// Lokasi persist indeks (inspeksi/debug); rebuild inkremental idempoten.
  final String graphPath;

  final void Function(String type, Map<String, dynamic> data)? onEvent;

  EntityGraphMemory? _graph;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'memory_multihop',
        description:
            'Retrieval multi-hop di atas fakta memori (HippoRAG, '
            'arXiv 2405.14831): graf entitas + Personalized PageRank, '
            'sehingga pertanyaan yang tersambung lewat entitas perantara '
            'tetap menemukan fakta target walau tidak berbagi kata. '
            'Aksi search|status. Deterministik tanpa LLM; query tanpa '
            'entitas cocok mengembalikan hasil kosong (fail-closed).',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'description': 'search | status.',
            },
            'query': {
              'type': 'string',
              'description': 'search: kueri retrieval.',
            },
            'top_k': {
              'type': 'integer',
              'description': 'search: jumlah hasil maksimum (default 5).',
            },
          },
          'required': ['action'],
        },
        risk: 'low',
        timeoutSec: 15,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = '${args['action'] ?? ''}'.trim();
    try {
      switch (action) {
        case 'search':
          return _done(await _search(args));
        case 'status':
          return _done(await _status());
      }
      return ToolResult(
        callId: '',
        content: jsonEncode(
          {'ok': false, 'error': 'action harus search|status'},
        ),
        isError: true,
      );
    } on ArgumentError catch (e) {
      return ToolResult(
        callId: '',
        content:
            jsonEncode({'ok': false, 'error': e.message ?? 'argumen tidak valid'}),
        isError: true,
      );
    } on StateError catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'ok': false, 'error': e.message}),
        isError: true,
      );
    } catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'ok': false, 'error': 'memory_multihop error: $e'}),
        isError: true,
      );
    }
  }

  ToolResult _done(Map<String, dynamic> data) => ToolResult(
        callId: '',
        content: jsonEncode({'ok': true, ...data}),
      );

  /// Fakta yang layak masuk indeks/peta search: state active + bi-temporal
  /// valid (defense-in-depth — provider runtime juga memfilter).
  Future<List<Fact>> _eligibleFacts() async {
    final now = DateTime.now().toUtc();
    return [
      for (final f in await factsProvider())
        if (f.state == 'active' && f.isActiveAt(now)) f,
    ];
  }

  Future<EntityGraphMemory> _ensureGraph(List<Fact> facts) async {
    final graph = _graph ??= EntityGraphMemory(path: graphPath);
    graph.indexFacts(facts);
    return graph;
  }

  Future<Map<String, dynamic>> _search(Map<String, dynamic> args) async {
    final query = (args['query'] as String? ?? '').trim();
    if (query.isEmpty) throw ArgumentError('query wajib ada');
    final topK = (args['top_k'] as num?)?.toInt() ?? 5;
    final facts = {for (final f in await _eligibleFacts()) f.id: f};
    final graph = await _ensureGraph(facts.values.toList());
    final hits = graph.search(query, facts: facts, topK: topK);
    _emit('memory.multihop.search', {
      'hits': hits.length,
      'hops_max': hits.isEmpty
          ? 0
          : hits.map((h) => h.hops).reduce((a, b) => a > b ? a : b),
    });
    return {
      'action': 'search',
      'query': query,
      'results': [
        for (final h in hits)
          {
            'id': h.factId,
            'text': facts[h.factId]?.text ?? '',
            'score': double.parse(h.score.toStringAsFixed(4)),
            'hops': h.hops,
            'matched_entities': h.matchedEntities,
          },
      ],
    };
  }

  Future<Map<String, dynamic>> _status() async {
    final facts = await _eligibleFacts();
    final graph = await _ensureGraph(facts);
    return {
      'action': 'status',
      'entities': graph.entityCount,
      'active_facts': facts.length,
      'graph': graphPath,
    };
  }

  void _emit(String type, Map<String, dynamic> data) {
    try {
      onEvent?.call(type, data);
    } catch (_) {} // best-effort
  }
}
