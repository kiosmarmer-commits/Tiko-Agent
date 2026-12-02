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
}) {
  final tokens = _tokenize(query);
  if (tokens.isEmpty) {
    return specs.take(k).toList();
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
  return [for (final (spec, _) in scored) spec].take(k).toList();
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
  ToolSearchTool(this._specsProvider);

  final List<ToolSpec> Function() _specsProvider;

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
    final matches = rankToolSpecs(_specsProvider(), query, k: k.clamp(1, 32));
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
    );
  }
}
