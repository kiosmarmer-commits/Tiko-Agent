// memory_amem (docs/70): catatan A-Mem self-organizing di atas layer
// memori — graph catatan lokal dengan keyword generation, contextual
// description, link generation, dan note evolution (arXiv 2502.12110),
// deterministik tanpa LLM. State JSON di workspace (.amem/notes.json).
// Opt-in: hanya terdaftar bila `agent.memory_amem: true` (default off).

import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

/// `memory_amem` — kelola graph catatan A-Mem:
/// - `add`: catat fakta/konteks; sangat mirip dengan catatan lama →
///   evolve (perkaya) alih-alih duplikat.
/// - `search`: retrieval dengan graph traversal satu hop.
/// - `related`: tetangga langsung satu catatan.
/// - `stats`: ringkasan graph (jumlah catatan, rata-rata link).
/// - `remove`: hapus catatan + tautannya.
class MemoryAmemTool implements Tool {
  MemoryAmemTool({
    DateTime Function()? clock,
    Future<List<double>> Function(String text)? embed,
  })  : _clock = clock,
        _embed = embed;

  final DateTime Function()? _clock;

  /// Embedder semantik opsional (dari `memory.embed`). null → Jaccard
  /// literal; terisi → link/evolve/search memakai campuran 0.5 keyword +
  /// 0.5 cosine (docs/70 §3 tindak lanjut).
  final Future<List<double>> Function(String text)? _embed;

  static const String _dirName = '.amem';
  static const String _fileName = 'notes.json';

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'memory_amem',
        description:
            'Graph memori A-Mem self-organizing (arXiv 2502.12110): '
            'catatan dengan keyword + deskripsi kontekstual + tautan '
            'antar-catatan + evolusi (konten sangat mirip memperkaya '
            'catatan lama, bukan duplikat). Aksi add|search|related|'
            'stats|remove. State lokal di workspace .amem/. Bila '
            '`memory.embed` aktif, link/evolve/search memakai campuran '
            'keyword + cosine semantik.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'description': 'add | search | related | stats | remove.',
            },
            'content': {
              'type': 'string',
              'description': 'add: isi catatan (fakta/preferensi/konteks).',
            },
            'tags': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': 'add: tag opsional.',
            },
            'query': {
              'type': 'string',
              'description': 'search: kueri retrieval.',
            },
            'top_k': {
              'type': 'integer',
              'description': 'search: jumlah hasil (default 5).',
            },
            'id': {
              'type': 'string',
              'description': 'related/remove: id catatan.',
            },
          },
          'required': ['action'],
        },
        risk: 'low',
        timeoutSec: 15,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = (args['action'] as String? ?? '').trim();
    try {
      final memory = _load(ctx.workspacePath);
      switch (action) {
        case 'add':
          return _done(await _add(memory, args, ctx));
        case 'search':
          return _done(await _search(memory, args));
        case 'related':
          return _done(_related(memory, args));
        case 'stats':
          return _done(_stats(memory));
        case 'remove':
          return _done(_remove(memory, args, ctx));
      }
      return ToolResult(
        callId: '',
        content: jsonEncode(
          {'ok': false, 'error': 'action harus add|search|related|stats|remove'},
        ),
        isError: true,
      );
    } on ArgumentError catch (e) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'ok': false, 'error': e.message ?? 'argumen tidak valid'}),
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
        content: jsonEncode({'ok': false, 'error': 'memory_amem error: $e'}),
        isError: true,
      );
    }
  }

  ToolResult _done(Map<String, dynamic> data) => ToolResult(
        callId: '',
        content: jsonEncode({'ok': true, ...data}),
      );

  File _storeFile(String workspace) {
    final dir = Directory(
      workspace.endsWith('/') ? '$workspace$_dirName' : '$workspace/$_dirName',
    );
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}/$_fileName');
  }

  AmemMemory _load(String workspace) {
    final memory = AmemMemory(clock: _clock, embed: _embed);
    final file = _storeFile(workspace);
    if (!file.existsSync()) return memory;
    final raw = file.readAsStringSync();
    if (raw.trim().isEmpty) return memory;
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) memory.loadJson(decoded);
    return memory;
  }

  void _save(String workspace, AmemMemory memory) {
    _storeFile(workspace).writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(memory.toJson()),
    );
  }

  Future<Map<String, dynamic>> _add(
    AmemMemory memory,
    Map<String, dynamic> args,
    ToolContext ctx,
  ) async {
    final content = (args['content'] as String? ?? '').trim();
    if (content.isEmpty) throw ArgumentError('content wajib ada');
    final tags = (args['tags'] as List?)
            ?.map((t) => '$t'.trim())
            .where((t) => t.isNotEmpty)
            .toList() ??
        const <String>[];
    final outcome = await memory.add(content, tags: tags);
    _save(ctx.workspacePath, memory);
    return {
      'action': outcome.evolvedFromId != null ? 'evolved' : 'added',
      if (outcome.evolvedFromId != null)
        'evolved_from': outcome.evolvedFromId
      else
        'id': outcome.note!.id,
      'evolution_count': outcome.note!.evolutionCount,
      'keywords': outcome.note!.keywords.toList()..sort(),
      'context': outcome.note!.context,
      'linked_ids': outcome.linkedIds..sort(),
      'total_notes': memory.length,
    };
  }

  Future<Map<String, dynamic>> _search(
    AmemMemory memory,
    Map<String, dynamic> args,
  ) async {
    final query = (args['query'] as String? ?? '').trim();
    if (query.isEmpty) throw ArgumentError('query wajib ada');
    final topK = args['top_k'] is int ? args['top_k'] as int : 5;
    final hits = await memory.search(query, topK: topK.clamp(1, 20));
    return {
      'items': [
        for (final h in hits)
          {
            'id': h.note.id,
            'score': _round(h.score),
            'direct': _round(h.direct),
            'via_link': _round(h.viaLink),
            'context': h.note.context,
            'content': h.note.content,
            'keywords': h.note.keywords.toList()..sort(),
          },
      ],
    };
  }

  Map<String, dynamic> _related(
    AmemMemory memory,
    Map<String, dynamic> args,
  ) {
    final id = (args['id'] as String? ?? '').trim();
    if (id.isEmpty) throw ArgumentError('id wajib ada');
    final related = memory.related(id);
    if (related.isEmpty && memory.byId(id) == null) {
      throw StateError('id tidak ditemukan: $id');
    }
    return {
      'id': id,
      'items': [
        for (final r in related)
          {
            'id': r.note.id,
            'score': _round(r.score),
            'context': r.note.context,
          },
      ],
    };
  }

  Map<String, dynamic> _stats(AmemMemory memory) {
    if (memory.length == 0) {
      return {'total_notes': 0, 'total_links': 0, 'avg_links': 0.0};
    }
    var totalLinks = 0;
    for (final n in memory.notes) {
      totalLinks += n.links.length;
    }
    return {
      'total_notes': memory.length,
      'total_links': totalLinks ~/ 2,
      'avg_links': _round(totalLinks / memory.length),
      'most_linked': [
        for (final n in (memory.notes.toList()
              ..sort((a, b) => b.links.length.compareTo(a.links.length)))
            .take(3))
          {'id': n.id, 'links': n.links.length},
      ],
    };
  }

  Map<String, dynamic> _remove(
    AmemMemory memory,
    Map<String, dynamic> args,
    ToolContext ctx,
  ) {
    final id = (args['id'] as String? ?? '').trim();
    if (id.isEmpty) throw ArgumentError('id wajib ada');
    if (!memory.remove(id)) {
      throw StateError('id tidak ditemukan: $id');
    }
    _save(ctx.workspacePath, memory);
    return {'removed': id, 'total_notes': memory.length};
  }

  double _round(double v) => (v * 1000).roundToDouble() / 1000;
}
