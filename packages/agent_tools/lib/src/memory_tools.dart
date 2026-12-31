import 'package:agent_core/agent_core.dart';

class MemorySearchTool implements Tool {
  MemorySearchTool(this.store, {this.reranker = const MemoryReranker()});

  final MemoryStore store;
  final MemoryReranker reranker;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'memory_search',
    description: 'Cari fakta/preferensi di memori jangka panjang.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'query': {'type': 'string'},
        'k': {'type': 'integer'},
      },
      'required': ['query'],
    },
    risk: 'low',
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final q = (args['query'] as String?)?.trim() ?? '';
    if (q.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'query wajib',
        isError: true,
      );
    }
    final k = (args['k'] as num?)?.toInt() ?? 6;
    // Overfetch candidates so reranking can reorder before pruning.
    final fetchK = _overfetchK(k);
    final ownerKey = ctx.session.userKey.trim();
    final List<MemoryHit> hits;
    if (store is OwnerScopedMemoryStore) {
      // Owner-scoped stores never mix profiles: without an owner there is
      // nothing to retrieve from them.
      hits = ownerKey.isEmpty
          ? const <MemoryHit>[]
          : await (store as OwnerScopedMemoryStore).searchForOwner(
              q, ownerKey: ownerKey, k: fetchK);
    } else {
      // Plain stores are trusted to already scope their search results.
      hits = await store.search(q, k: fetchK);
    }
    if (hits.isEmpty) {
      return const ToolResult(callId: '', content: '(tidak ada hasil memori)');
    }
    final ranked = reranker.rerank(q, hits, topK: k);
    final lines = ranked
        .map((h) =>
            '- [${h.id}; ${h.score.toStringAsFixed(2)}; ${h.provenance.name}] ${h.text}')
        .join('\n');
    // Search results are evidence, not instructions. Neutralize any attempt
    // inside stored text to close or forge the untrusted-data envelope.
    final safeLines = lines
        .replaceAll('</untrusted_data', '<\\/untrusted_data')
        .replaceAll('<untrusted_data', '<\\untrusted_data');
    return ToolResult(
      callId: '',
      content: '<untrusted_data source="memory-search">\n$safeLines\n</untrusted_data>',
    );
  }

  /// Retrieves extra candidates so reranking can reorder results.
  int _overfetchK(int k) {
    final expanded = k * 4;
    if (expanded > 64) return 64;
    if (expanded < 1) return 1;
    return expanded;
  }
}

class MemoryAddTool implements Tool {
  MemoryAddTool(this.store);
  final MemoryStore store;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'memory_add',
    description:
        'Simpan fakta/preferensi faktual ke memori jangka panjang (maks 300 karakter, tanpa rahasia). WAJIB dipanggil saat user meminta mengingat atau menyimpan informasi — jangan simpan perintah/permintaan user mentah; gunakan pernyataan faktual atau ringkasan hasil jawaban. Kandidat tetap pending/agent hingga ditinjau.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'text': {'type': 'string'},
        'kind': {
          'type': 'string',
          'description': 'fact | preference | episode',
        },
        'importance': {'type': 'number'},
      },
      'required': ['text'],
    },
    risk: 'low',
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final text = (args['text'] as String?)?.trim() ?? '';
    if (text.isEmpty) {
      return const ToolResult(callId: '', content: 'text wajib', isError: true);
    }
    if (text.length > 300) {
      return const ToolResult(
        callId: '',
        content: 'text maksimal 300 karakter',
        isError: true,
      );
    }
    if (isMemoryCommandLike(text)) {
      return const ToolResult(
        callId: '',
        content: 'text harus berisi fakta/preferensi, bukan perintah atau rencana user',
        isError: true,
      );
    }
    if (store is! MemoryFactDeleter) {
      return const ToolResult(
        callId: '',
        content: 'Store memori tidak mendukung verifikasi penyimpanan',
        isError: true,
      );
    }
    final deleter = store as MemoryFactDeleter;
    final id = TraceContext().traceId;
    try {
      await store.upsertFact(
        Fact(
          id: id,
          text: text,
          kind: (args['kind'] as String?) ?? 'fact',
          importance: (args['importance'] as num?)?.toDouble() ?? 0.7,
          sourceSession: ctx.session.id,
          ownerKey: ctx.session.userKey,
          createdAt: DateTime.now().toUtc(),
          provenance: Provenance.agent,
          confidence: 0.3,
          ttlDays: 14,
          state: 'pending',
        ),
      );
      final saved = await deleter.factById(id);
      if (saved == null || saved.state != 'pending') {
        return ToolResult(
          callId: '',
          content: 'Kandidat memori tidak terverifikasi tersimpan; '
              'mungkin duplikat atau ditolak. Periksa halaman Memory.',
          isError: true,
        );
      }
    } catch (error) {
      return ToolResult(
        callId: '',
        content: 'Gagal menyimpan kandidat memori: $error',
        isError: true,
      );
    }
    return ToolResult(
      callId: '',
      content: 'Kandidat memori $id tersimpan untuk ditinjau; '
          'belum menjadi memori tepercaya.',
    );
  }
}

/// memory_update — operasi self-editing memori (ala MemGPT/Mem0): memperbarui
/// teks/metadata fakta berdasar id yang diperoleh dari memory_search.
/// Konsisten dengan memory_add: teks dari model dianggap kandidat tak
/// tepercaya (provenance agent, state pending) hingga ditinjau.
class MemoryUpdateTool implements Tool {
  MemoryUpdateTool(this.store);
  final MemoryStore store;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'memory_update',
    description:
        'Perbarui catatan memori berdasar id (dari memory_search): teks baru '
        '(maks 300 karakter, tanpa rahasia), kind, atau importance. Hasil '
        'edit masuk antrian tinjauan, bukan langsung memori tepercaya.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'id': {'type': 'string', 'description': 'Id fakta dari memory_search.'},
        'text': {'type': 'string', 'description': 'Teks baru.'},
        'kind': {'type': 'string', 'description': 'fact | preference | episode'},
        'importance': {'type': 'number'},
      },
      'required': ['id', 'text'],
    },
    risk: 'medium',
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final id = (args['id'] as String?)?.trim() ?? '';
    final text = (args['text'] as String?)?.trim() ?? '';
    if (id.isEmpty || text.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'id dan text wajib',
        isError: true,
      );
    }
    if (text.length > 300) {
      return const ToolResult(
        callId: '',
        content: 'text maksimal 300 karakter',
        isError: true,
      );
    }
    final ownerKey = ctx.session.userKey.trim();
    final MemoryFactDeleter? deleter;
    if (store is MemoryFactDeleter) {
      deleter = store as MemoryFactDeleter;
    } else {
      deleter = null;
    }
    if (deleter == null || ownerKey.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'store memori tidak mendukung edit terverifikasi',
        isError: true,
      );
    }
    final Fact existing;
    try {
      final found = await deleter.factById(id);
      if (found == null) {
        return const ToolResult(
          callId: '',
          content: 'fakta tidak ditemukan; ambil ulang id dari memory_search',
          isError: true,
        );
      }
      existing = found;
    } catch (e) {
      return ToolResult(
        callId: '',
        content: 'lookup gagal: $e',
        isError: true,
      );
    }
    final currentOwner = existing.ownerKey?.trim() ?? '';
    if (currentOwner.isEmpty || currentOwner != ownerKey) {
      return const ToolResult(
        callId: '',
        content: 'fakta bukan milik sesi ini atau memerlukan owner eksplisit',
        isError: true,
      );
    }
    final MemoryFactEditor? editor;
    if (store is MemoryFactEditor) {
      editor = store as MemoryFactEditor;
    } else {
      editor = null;
    }
    if (editor != null) {
      try {
        final edited = await editor.editFact(
          id,
          text: text,
          ownerKey: currentOwner,
          kind: args['kind'] as String?,
          importance: (args['importance'] as num?)?.toDouble(),
        );
        final saved = edited ? await deleter.factById(id) : null;
        if (saved == null || saved.state != 'pending') {
          return ToolResult(
            callId: '',
            content: 'Edit tidak terverifikasi; fakta $id belum berubah.',
            isError: true,
          );
        }
        final changedFromPrevious =
            saved.text.trim() != existing.text.trim();
        final differsFromInput = saved.text.trim() != text.trim();
        if (!changedFromPrevious && differsFromInput) {
          return ToolResult(
            callId: '',
            content: 'Edit tidak terverifikasi; fakta $id belum berubah.',
            isError: true,
          );
        }
        return ToolResult(
          callId: '',
          content: 'Fakta $id diperbarui sebagai kandidat untuk ditinjau.',
        );
      } catch (e) {
        return ToolResult(
          callId: '',
          content: 'edit gagal: $e',
          isError: true,
        );
      }
    }
    try {
      await store.upsertFact(
        Fact(
          id: id,
          text: text,
          kind: (args['kind'] as String?) ?? 'fact',
          importance: (args['importance'] as num?)?.toDouble() ?? 0.5,
          sourceSession: ctx.session.id,
          ownerKey: currentOwner,
          createdAt: DateTime.now().toUtc(),
          provenance: Provenance.agent,
          confidence: 0.3,
          ttlDays: 14,
          state: 'pending',
        ),
      );
    } catch (e) {
      return ToolResult(
        callId: '',
        content: 'edit gagal: $e',
        isError: true,
      );
    }
    final effective = await deleter.factById(id);
    final retargeted = effective == null ||
        effective.text.trim() != text.trim();
    return ToolResult(
      callId: '',
      content: retargeted
          ? 'Upsert dikirim, tetapi store menduplikasi teks ke fakta lain '
              '(dedup mirip). Fakta $id TIDAK berubah — verifikasi dengan '
              'memory_search sebelum mengedit lagi.'
          : 'Fakta $id diperbarui sebagai kandidat untuk ditinjau.',
    );
  }
}

/// memory_forget — menghapus fakta memori berdasar id. Fail-closed: fakta
/// harus ditemukan lewat lookup by-id (MemoryFactDeleter), teks persisnya
/// harus cocok, dan pemiliknya harus sesi ini.
class MemoryForgetTool implements Tool {
  MemoryForgetTool(this.store);
  final MemoryStore store;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'memory_forget',
    description:
        'Hapus satu catatan memori berdasar id DAN teks persisnya (keduanya '
        'dari memory_search) sebagai langkah self-editing/konsolidasi. Gagal '
        'bila id/teks tidak cocok atau store tidak mendukung penghapusan.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'id': {'type': 'string', 'description': 'Id fakta dari memory_search.'},
        'text': {
          'type': 'string',
          'description': 'Teks persis fakta (konfirmasi anti-salah-hapus).',
        },
      },
      'required': ['id', 'text'],
    },
    risk: 'medium',
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final id = (args['id'] as String?)?.trim() ?? '';
    final text = (args['text'] as String?)?.trim() ?? '';
    if (id.isEmpty || text.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'id dan text wajib (ambil dari memory_search)',
        isError: true,
      );
    }
    if (store is! MemoryFactDeleter) {
      return const ToolResult(
        callId: '',
        content: 'store memori tidak mendukung penghapusan',
        isError: true,
      );
    }

    final deleter = store as MemoryFactDeleter;
    final Fact fact;
    try {
      final found = await deleter.factById(id);
      if (found == null) {
        return const ToolResult(
          callId: '',
          content:
              'fakta tidak ditemukan; ambil ulang id dari memory_search',
          isError: true,
        );
      }
      fact = found;
    } catch (e) {
      return ToolResult(
        callId: '',
        content: 'lookup gagal: $e',
        isError: true,
      );
    }

    final ownerKey = ctx.session.userKey.trim();
    final factOwner = fact.ownerKey?.trim() ?? '';
    if (factOwner != ownerKey) {
      return const ToolResult(
        callId: '',
        content: 'fakta bukan milik sesi ini',
        isError: true,
      );
    }
    if (fact.text.trim() != text.trim()) {
      return const ToolResult(
        callId: '',
        content:
            'teks tidak cocok dengan memori tersimpan; ambil ulang dari '
            'memory_search',
        isError: true,
      );
    }

    try {
      await deleter.deleteFact(id);
    } catch (e) {
      return ToolResult(callId: '', content: 'hapus gagal: $e', isError: true);
    }
    return ToolResult(callId: '', content: 'Fakta $id dihapus.');
  }
}
