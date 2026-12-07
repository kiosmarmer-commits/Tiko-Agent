import 'package:agent_tools/agent_tools.dart';

/// CLI `tiko eval mcp <corpus.json> [--server ID]` (M2, docs/35 §4):
/// menjalankan korpus eval terprogram di atas klien MCP produksi yang sudah
/// dimuat runtime (oauth, fallback legacy, allowlist — semua jalur loader).
///
/// Output JSON-first berisi ringkasan harness (`McpEvalSummary.toJson()`)
/// plus id server. Exit code ditentukan pemanggil: 0 bila semua kasus lulus,
/// 1 bila ada yang gagal (gerbang regresi).
Future<Map<String, dynamic>> runEvalMcp({
  required McpToolLoader loader,
  required String corpusPath,
  String? serverId,
}) async {
  final readyIds = [
    for (final status in loader.statuses)
      if (status['status'] == 'ready') status['id'] as String,
  ];
  if (readyIds.isEmpty) {
    throw ArgumentError(
      'tidak ada server MCP berstatus ready — periksa `tiko status` / config '
      'mcp.servers',
    );
  }
  final id = serverId ??
      (readyIds.length == 1
          ? readyIds.single
          : throw ArgumentError(
              'beberapa server MCP ready (${readyIds.join(', ')}) — '
              'wajib --server <id>',
            ));
  if (!readyIds.contains(id)) {
    throw ArgumentError(
      'server "$id" tidak dikenal atau tidak ready — yang tersedia: '
      '${readyIds.join(', ')}',
    );
  }
  final server = loader.clientById(id);
  if (server == null) {
    throw ArgumentError('klien untuk server "$id" tidak ditemukan');
  }
  final cases = McpEvalHarness.loadCorpus(corpusPath);
  final summary = await McpEvalHarness(server: server).evaluate(cases);
  return {
    'server': id,
    ...summary.toJson(),
  };
}
