import 'dart:convert';
import 'dart:math' as math;

import 'package:agent_core/agent_core.dart';

/// Dynamic tool discovery (P2): instead of always sending every tool schema
/// to the model, a large registry exposes a relevance-ranked subset plus a
/// `tool_search` meta-tool so the model can pull additional schemas on
/// demand.
///
/// Scoring is deterministic keyword matching over name and description,
/// weighted by IDF (rare tokens dominate) plus light ID/EN synonym
/// expansion:
/// - exact tool-name match in the query: +10
/// - query contains tool name: +6
/// - name token match: +4 x IDF
/// - description token match: +1 x IDF (bila lebih dari 5 token deskripsi
///   yang cocok: +1 tambahan per token kelebihan)
/// Ties break by name ascending.

/// Ekspansi sinonim ID/EN ringan: kata kunci Indonesia dipetakan ke padanan
/// Inggris yang lazim muncul di nama/deskripsi tool (dua arah untuk beberapa
/// pasangan umum). Deterministik; hanya menambah kandidat skor, tidak
/// mengubah aturan skor dasar.
const Map<String, List<String>> _synonyms = {
  'cari': ['search', 'find', 'lookup', 'query'],
  'search': ['cari'],
  'buat': ['create', 'make', 'new'],
  'create': ['buat'],
  'hapus': ['delete', 'remove'],
  'delete': ['hapus'],
  'lihat': ['read', 'view', 'show', 'list'],
  'simpan': ['write', 'save', 'store'],
  'tulis': ['write', 'save'],
  'hitung': ['calc', 'calculate', 'compute'],
  'calc': ['hitung'],
  'unduh': ['download', 'fetch'],
  'download': ['unduh'],
  'jalan': ['run', 'exec', 'execute'],
  'jalankan': ['run', 'exec', 'execute'],
  'memori': ['memory'],
  'memory': ['memori'],
  'alat': ['tool'],
  'jadwal': ['schedule', 'cron'],
  'schedule': ['jadwal'],
  'prediksi': ['forecast', 'predict'],
  'forecast': ['prediksi'],
  'gambar': ['image'],
  'image': ['gambar'],
  'surel': ['email'],
  'web': ['internet'],
  'file': ['berkas'],
  'update': ['edit', 'perbarui'],
  'perbarui': ['update', 'edit'],
  'kirim': ['send'],
  'send': ['kirim'],
  // R12 — hasil ToolRet-lite: gap kosakata natural → istilah tool.
  'ubah': ['patch', 'edit', 'update'],
  'patch': ['ubah', 'edit'],
  'edit': ['ubah', 'patch'],
  'berita': ['web', 'news', 'search'],
  'terbaru': ['web', 'news'],
  'temukan': ['find', 'cari', 'search'],
  'definisi': ['code', 'kode', 'class'],
  'kelas': ['class', 'code', 'kode'],
  'commit': ['git'],
  'git': ['commit'],
  'backup': ['schedule', 'jadwal', 'cron'],
  'tabel': ['database', 'sqlite', 'db'],
  'database': ['sqlite', 'db'],
  'biaya': ['cost', 'usage', 'token'],
  'invoice': ['session', 'riwayat', 'sesi'],
  'riwayat': ['session', 'sesi'],
  'sesi': ['session', 'riwayat'],
  'error': ['log', 'observability'],
  'gagal': ['log', 'error', 'observability'],
  'log': ['error', 'observability'],
  'dokumen': ['rag', 'dokumentasi', 'docs'],
};

/// Ranks [specs] against [query] and returns the top [k] most relevant.
///
/// Skoring memakai IDF agar token langka (spesifik) lebih menentukan
/// daripada token yang muncul di hampir semua deskripsi; sinonim ID/EN
/// diperlakukan setara token asalnya.
List<ToolSpec> rankToolSpecs(
  List<ToolSpec> specs,
  String query, {
  int k = 12,
}) => [for (final (spec, _) in _rankLexical(specs, query)) spec].take(k)
      .toList();

/// Skor gabungan hybrid (T1, docs/35 §3): lexical IDF + cosine vektor
/// digabung Reciprocal Rank Fusion (RRF, k=60). Kembalikan pasangan
/// (spec, skor RRF) terurut menurun.
List<(ToolSpec, double)> _hybridScore(
  List<ToolSpec> specs,
  String query,
  List<ToolSpec> lexOrder,
  Map<String, List<double>> vectors,
) {
  const rrfK = 60.0;
  final score = <String, double>{};
  for (var i = 0; i < lexOrder.length; i++) {
    score[lexOrder[i].name] =
        (score[lexOrder[i].name] ?? 0) + 1 / (rrfK + i + 1);
  }
  final qVec = vectors['\u0000query'];
  if (qVec != null) {
    final vecScored = <(String, double)>[];
    for (final spec in specs) {
      final v = vectors[spec.name];
      if (v == null || v.isEmpty || qVec.isEmpty) continue;
      vecScored.add((spec.name, _cosine(qVec, v)));
    }
    vecScored.sort((a, b) => b.$2.compareTo(a.$2));
    for (var i = 0; i < vecScored.length; i++) {
      score[vecScored[i].$1] =
          (score[vecScored[i].$1] ?? 0) + 1 / (rrfK + i + 1);
    }
  }
  final byName = {for (final s in specs) s.name: s};
  final ranked = score.entries.where((e) => byName.containsKey(e.key)).toList()
    ..sort((a, b) {
      final byScore = b.value.compareTo(a.value);
      if (byScore != 0) return byScore;
      return a.key.compareTo(b.key);
    });
  return [for (final e in ranked) (byName[e.key]!, e.value)];
}

/// Cosine similarity deterministik; vektor panjang beda → 0 (fail-closed).
double _cosine(List<double> a, List<double> b) {
  if (a.length != b.length) return 0;
  var dot = 0.0, na = 0.0, nb = 0.0;
  for (var i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  if (na == 0 || nb == 0) return 0;
  return dot / (math.sqrt(na) * math.sqrt(nb));
}

List<(ToolSpec, double)> _rankLexical(List<ToolSpec> specs, String query) {
  final tokens = _tokenize(query);
  if (tokens.isEmpty) {
    return [for (final s in specs) (s, 0.0)];
  }

  // Kandidat termasuk sinonimnya; bobot setengah dari token asli.
  final expanded = <String, double>{
    for (final t in tokens) t: 1.0,
  };
  for (final t in tokens) {
    for (final syn in _synonyms[t] ?? const <String>[]) {
      if (!expanded.containsKey(syn)) expanded[syn] = 0.5;
    }
  }

  // IDF dari korpus name+description (smoothing +1).
  final df = <String, int>{};
  for (final spec in specs) {
    final doc = _tokenize('${spec.name} ${spec.description}').join(' ');
    for (final term in expanded.keys) {
      if (doc.contains(term)) {
        df[term] = (df[term] ?? 0) + 1;
      }
    }
  }
  double idf(String term) {
    final n = specs.length;
    final d = df[term] ?? 0;
    return math.log(1 + n / (1 + d));
  }

  final scored = <(ToolSpec, double)>[];
  for (final spec in specs) {
    final nameLower = spec.name.toLowerCase();
    final descLower = spec.description.toLowerCase();
    var score = 0.0;
    if (nameLower == query.trim().toLowerCase()) score += 10;
    if (query.trim().toLowerCase().contains(nameLower)) score += 6;
    // T1: hitungan token deskripsi di level spec (bukan per token query)
    // agar bonus "> 5 token" benar-benar bisa terpenuhi.
    var descTokenHits = 0;
    for (final entry in expanded.entries) {
      final token = entry.key;
      final weight = entry.value * idf(token);
      if (nameLower.contains(token)) score += 4 * weight;
      if (descLower.contains(token)) {
        descTokenHits++;
        score += 1 * weight;
      }
    }
    if (descTokenHits > 5) score += descTokenHits - 5;
    if (score > 0) scored.add((spec, score));
  }
  scored.sort((a, b) {
    final byScore = b.$2.compareTo(a.$2);
    if (byScore != 0) return byScore;
    return a.$1.name.compareTo(b.$1.name);
  });
  return scored;
}

/// T2: tokenizer unicode (konsisten dengan FTS agent_memory) — teks
/// beraksara/CJK tetap menghasilkan token. Min-length 2 agar istilah pendek
/// yang memang nama tool ("db", "ai") tidak hilang.
Set<String> _tokenize(String query) {
  return query
      .toLowerCase()
      .split(RegExp(r'[^\p{L}\p{N}_]+', unicode: true))
      .where((t) => t.length >= 2)
      .toSet();
}

/// Meta-tool the model calls to discover tool schemas that were not included
/// in its context. Read-only: it only exposes specs already registered.
class ToolSearchTool implements Tool {
  ToolSearchTool(this._specsProvider, {Future<List<double>> Function(String)? embedder})
      : _embedder = embedder;

  final List<ToolSpec> Function() _specsProvider;

  /// T1 (docs/35 §3): embedder opsional untuk reranking hybrid
  /// (lexical IDF + cosine vektor via RRF). Null / gagal → murni lexical
  /// (fail-closed). Cache embedding di memori, kunci `name|hash deskripsi`
  /// agar schema berubah otomatis dihitung ulang.
  final Future<List<double>> Function(String)? _embedder;
  final Map<String, List<double>> _vectorCache = {};
  String _embedKey(ToolSpec s) => '${s.name}|${s.description.hashCode}';

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'tool_search',
        description:
            'Cari tool berdasarkan kata kunci; kembalikan skema tool yang cocok. '
            'Gunakan bila tool yang dibutuhkan tidak ada di daftar tool aktif.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'query': {
              'type': 'string',
              'description': 'Kata kunci nama/fungsi tool',
            },
            'k': {
              'type': 'integer',
              'description': 'Maksimum hasil (default 8)',
            },
          },
          'required': ['query'],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final query = args['query']?.toString() ?? '';
    if (query.trim().isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'query wajib diisi',
        isError: true,
      );
    }
    final k = (args['k'] as num?)?.toInt() ?? 8;
    final specs = _specsProvider();
    final matches = await _rank(specs, query, k: k.clamp(1, 32));
    final payload = [
      for (final m in matches)
        {
          'name': m.name,
          'description': m.description,
          'parameters': m.inputSchema,
          'risk': m.risk,
        },
    ];
    return ToolResult(
      callId: '',
      content: payload.isEmpty
          ? 'Tidak ada tool yang cocok untuk "$query".'
          : jsonEncode(payload),
      discoveredTools: matches,
    );
  }

  /// Perankingan dengan reranker hybrid bila embedder tersedia; setiap
  /// kegagalan embedding tidak pernah menggagalkan pencarian (lexical saja).
  Future<List<ToolSpec>> _rank(
    List<ToolSpec> specs,
    String query, {
    required int k,
  }) async {
    final embedder = _embedder;
    if (embedder == null || specs.isEmpty) {
      return rankToolSpecs(specs, query, k: k);
    }
    try {
      final vectors = <String, List<double>>{};
      final qVec = await embedder(query);
      if (qVec.isEmpty) return rankToolSpecs(specs, query, k: k);
      vectors['\u0000query'] = qVec;
      for (final spec in specs) {
        final key = _embedKey(spec);
        var vec = _vectorCache[key];
        if (vec == null) {
          vec = await embedder('${spec.name} ${spec.description}');
          if (vec.isEmpty) return rankToolSpecs(specs, query, k: k);
          _vectorCache[key] = vec;
          if (_vectorCache.length > 2048) _vectorCache.remove(_vectorCache.keys.first);
        }
        vectors[spec.name] = vec;
      }
      final lexOrder = [
        for (final (spec, _) in _rankLexical(specs, query)) spec
      ];
      return [
        for (final (spec, _) in _hybridScore(specs, query, lexOrder, vectors))
          spec
      ].take(k).toList();
    } catch (_) {
      // best-effort — embedding gagal (provider down, format aneh) → lexical.
      return rankToolSpecs(specs, query, k: k);
    }
  }
}
