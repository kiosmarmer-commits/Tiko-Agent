part of 'tiko_runtime.dart';

/// Memory Explorer (GUI-P1-12, fase 3 strangler): API baca/tulis kurasi
/// MEMORY.md/USER.md, entri layered memory, dan sumber RAG — dipisah dari
/// TikoRuntime tanpa perilaku baru. Host wiring (agentd) dan kontrak GUI
/// memanggil via `rt.memoryExplorer.*`; TikoRuntime tetap composition root.
class MemoryExplorer {
  MemoryExplorer(this._rt);

  final TikoRuntime _rt;

  String get _layeredMemoryPath => p.join(_rt.dataDir, 'layered_memory.json');

  /// Memory Explorer (GUI-P1-12, read): isi kurasi MEMORY.md/USER.md +
  /// anggaran karakter.
  Map<String, dynamic> memoryCuratedGet() => {
        'memory': {
          'text': _rt.curatedMemory.memoryText,
          'chars': _rt.curatedMemory.memoryText.length,
        },
        'user': {
          'text': _rt.curatedMemory.userText,
          'chars': _rt.curatedMemory.userText.length,
        },
        'budget': _rt.curatedMemory.charBudget,
        'used': _rt.curatedMemory.usedChars,
      };

  /// Memory Explorer (GUI-P1-12, write): ganti penuh satu file kurasi.
  /// Gagal (ArgumentError -> 400) bila gabungan kedua file melebihi anggaran.
  Future<Map<String, dynamic>> memoryCuratedSet({
    required String file,
    required String text,
  }) async {
    final isUser = file == 'user';
    if (!isUser && file != 'memory') {
      throw ArgumentError("file harus 'memory' atau 'user'");
    }
    final projected = _rt.curatedMemory.usedChars -
        (isUser
            ? _rt.curatedMemory.userText.length
            : _rt.curatedMemory.memoryText.length) +
        text.length;
    if (projected > _rt.curatedMemory.charBudget) {
      throw ArgumentError(
          'melebihi anggaran ${_rt.curatedMemory.charBudget} karakter (terproyeksi $projected)');
    }
    if (isUser) {
      _rt.curatedMemory.userText = text;
    } else {
      _rt.curatedMemory.memoryText = text;
    }
    await _rt.curatedMemory.save();
    return {
      'ok': true,
      'used': _rt.curatedMemory.usedChars,
      'budget': _rt.curatedMemory.charBudget,
    };
  }

  /// Memory Explorer (GUI-P1-12, read): entri berlapis. Dengan [query]
  /// memakai retrieval lintas lapis (skor x relevansi); tanpa query
  /// seluruh entri diurutkan terbaru dulu. Sertakan stats per lapisan.
  Map<String, dynamic> memoryLayersGet({String? query, int limit = 200}) {
    final capped = limit.clamp(1, 500);
    List<MemoryEntry> entries;
    if (query != null && query.trim().isNotEmpty) {
      entries = _rt.layeredMemory.retrieve(query.trim(), k: capped);
    } else {
      final all = _rt.layeredMemory.all.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      entries = all.take(capped).toList();
    }
    return {
      'stats': _rt.layeredMemory.stats(),
      'entries': [for (final e in entries) _layerEntryMap(e)],
      'total': _rt.layeredMemory.length,
      'truncated': _rt.layeredMemory.length > entries.length,
    };
  }

  Map<String, dynamic> _layerEntryMap(MemoryEntry e) {
    return {
      'id': e.id,
      'layer': e.layer.name,
      'text': e.text,
      'importance': e.importance,
      'tags': e.tags,
      'access_count': e.accessCount,
      'created_at': e.createdAt.toIso8601String(),
      'last_accessed_at': e.lastAccessedAt.toIso8601String(),
      'owner_key': e.ownerKey,
      'source_session': e.sourceSession,
    };
  }

  /// Memory Explorer (GUI-P1-12, write): tambah entri berlapis + persist.
  Future<Map<String, dynamic>> memoryLayerAdd({
    required String layer,
    required String text,
    double importance = 0.5,
    List<String> tags = const [],
    String? ownerKey,
    String? sourceSession,
  }) async {
    final matches = MemoryLayerType.values.where((t) => t.name == layer);
    if (matches.isEmpty) {
      throw ArgumentError('layer harus episodic/semantic/procedural');
    }
    if (text.trim().isEmpty) {
      throw ArgumentError('text wajib diisi');
    }
    final entry = _rt.layeredMemory.add(
      matches.first,
      text,
      importance: importance,
      tags: tags,
      ownerKey: ownerKey,
      sourceSession: sourceSession,
    );
    await _rt.layeredMemory.save(_layeredMemoryPath);
    return _layerEntryMap(entry);
  }

  /// Memory Explorer (GUI-P1-12, write): hapus entri berlapis + persist.
  /// StateError -> 404 bila id tidak ada.
  Future<bool> memoryLayerDelete(String id) async {
    final ok = _rt.layeredMemory.remove(id);
    if (!ok) throw StateError('entri berlapis tidak ditemukan: $id');
    await _rt.layeredMemory.save(_layeredMemoryPath);
    return true;
  }

  /// Memory Explorer (GUI-P1-12, read): sumber RAG dikelompokkan per
  /// dokumen (jumlah chunk + ukuran teks); read-only.
  Map<String, dynamic> memoryRagSources({int limit = 200}) {
    final capped = limit.clamp(1, 1000);
    final docs = <String, Map<String, dynamic>>{};
    for (final chunk in _rt.ragPipeline.chunks) {
      final doc = docs.putIfAbsent(chunk.docId, () => <String, dynamic>{
            'doc_id': chunk.docId,
            'chunks': 0,
            'chars': 0,
            'preview': '',
          });
      doc['chunks'] = (doc['chunks'] as int) + 1;
      doc['chars'] = (doc['chars'] as int) + chunk.text.length;
      if ((doc['preview'] as String).isEmpty) {
        doc['preview'] = chunk.text.trim().length > 120
            ? '${chunk.text.trim().substring(0, 120)}\u2026'
            : chunk.text.trim();
      }
    }
    final list = docs.values.toList()
      ..sort((a, b) => (b['chunks'] as int).compareTo(a['chunks'] as int));
    return {
      'chunk_count': _rt.ragPipeline.chunkCount,
      'docs': list.take(capped).toList(),
      'truncated': list.length > capped,
    };
  }
}
