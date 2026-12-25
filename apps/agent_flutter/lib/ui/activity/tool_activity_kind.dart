/// Jenis aktivitas tool untuk glyph animasi chat (AV-020, AV-021).
///
/// Predikat kategori di berkas ini adalah satu-satunya sumber kebenaran
/// pencocokan nama tool. `turn_progress_strip.dart` meneruskan predikat
/// privatnya (`_isWriteTool`, dst.) ke fungsi publik di sini, sehingga ikon
/// statis (`toolIconFor`) dan glyph animasi selalu memilih kategori yang sama.
library;

/// Delapan jenis aktivitas. `approval` ditentukan oleh fase, bukan nama tool.
enum ToolActivityKind {
  fileRead,
  fileWrite,
  web,
  shell,
  mcp,
  memory,
  approval,
  generic,
}

/// Nama tool diharapkan sudah berhuruf kecil (sama seperti `toolIconFor`).
bool isWriteToolName(String name) =>
    name.contains('write') || name.contains('patch') || name.contains('edit');

bool isFileToolName(String name) =>
    name.contains('file') || name.contains('read') || name.contains('list');

bool isWebToolName(String name) =>
    name.contains('web') || name.contains('search') || name.contains('fetch');

bool isShellToolName(String name) =>
    name.contains('shell') || name.contains('bash') || name.contains('run');

bool isMemoryToolName(String name) => name.contains('memory');

bool isMcpToolName(String name) => name.contains('mcp');

/// Memetakan nama tool ke [ToolActivityKind] dengan urutan prioritas yang sama
/// dengan `toolIconFor`: write, mcp, file, web, shell, memory, generic.
///
/// MCP dicek sebelum file karena nama seperti `mcp_github_list` mengandung
/// `list`. [approvalPhase] mengalahkan nama tool.
ToolActivityKind toolActivityKindFor(
  String? toolName, {
  bool approvalPhase = false,
}) {
  if (approvalPhase) return ToolActivityKind.approval;
  final name = (toolName ?? '').toLowerCase();
  if (isWriteToolName(name)) return ToolActivityKind.fileWrite;
  if (isMcpToolName(name)) return ToolActivityKind.mcp;
  if (isFileToolName(name)) return ToolActivityKind.fileRead;
  if (isWebToolName(name)) return ToolActivityKind.web;
  if (isShellToolName(name)) return ToolActivityKind.shell;
  if (isMemoryToolName(name)) return ToolActivityKind.memory;
  return ToolActivityKind.generic;
}
