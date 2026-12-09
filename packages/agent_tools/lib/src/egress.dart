import 'package:agent_core/agent_core.dart';

/// Pemeriksaan egress jaringan per-tool berdasarkan ToolContext.egress.
///
/// null = diizinkan (atau tidak ada kebijakan); non-null = pesan penolakan
/// yang siap dijadikan konten ToolResult error. Tool jaringan wajib
/// memanggil ini sebelum request keluar (fail-closed). Nama tool otomatis
/// diambil dari spec tool bila tersedia; fallback `'*'` (rule wildcard).
String? egressCheck(Tool tool, ToolContext ctx, String url) {
  final policy = ctx.egress;
  if (policy == null || policy.isEmpty) return null;
  return policy.check(tool.spec.name, url) ?? policy.check('*', url);
}
