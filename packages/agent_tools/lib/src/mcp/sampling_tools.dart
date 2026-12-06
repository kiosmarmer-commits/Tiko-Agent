/// Validasi parameter `sampling/createMessage` dengan tool calling
/// (SEP-1577, MCP 2025-11-25 — docs/35 §4): server boleh menyertakan
/// `tools` (daftar tool definition) dan `toolChoice` pada request sampling
/// ke client. Validator ini bersama untuk transport stdio dan HTTP supaya
/// kedua jalur menegakkan aturan yang sama (fail-closed: malformed →
/// error -32602, bukan diteruskan buta ke provider).
class SamplingToolsValidation {
  const SamplingToolsValidation._();

  /// Null bila valid; pesan error bila malformed.
  static String? validate(Map<String, dynamic> params) {
    final tools = params['tools'];
    if (tools == null) {
      // Tanpa `tools` tetap valid (sampling klasik tanpa tool).
      if (params.containsKey('toolChoice')) {
        return 'toolChoice tanpa tools tidak valid (SEP-1577)';
      }
      return null;
    }
    if (tools is! List || tools.isEmpty) {
      return 'tools harus list tidak kosong berisi tool definition';
    }
    for (final t in tools) {
      if (t is! Map) return 'setiap elemen tools harus object';
      final name = t['name'];
      if (name is! String || name.isEmpty) {
        return 'tool definition wajib punya name (string)';
      }
      final schema = t['inputSchema'];
      if (schema is! Map) {
        return 'tool definition "$name" wajib punya inputSchema (object)';
      }
    }
    final names = <String>{};
    for (final t in tools) {
      final name = t['name'] as String;
      if (!names.add(name)) {
        return 'tool definition duplikat: "$name"';
      }
    }
    final choice = params['toolChoice'];
    if (choice == null) return null;
    if (choice is String) {
      if (!const {'auto', 'none', 'required'}.contains(choice)) {
        return 'toolChoice string harus auto|none|required';
      }
      return null;
    }
    if (choice is Map) {
      final type = choice['type'];
      if (type == 'tool') {
        final name = choice['name'];
        if (name is! String || !names.contains(name)) {
          return 'toolChoice {type: tool} wajib menyebut nama dari tools';
        }
        return null;
      }
      if (type is String && const {'auto', 'none', 'required'}.contains(type)) {
        return null;
      }
      return 'toolChoice object harus {type: auto|none|required|tool}';
    }
    return 'toolChoice harus string auto|none|required atau object';
  }

  /// Nama tool yang dipilih server (bila toolChoice memilih tool spesifik);
  /// null bila auto/tanpa choice.
  static String? chosenTool(Map<String, dynamic> params) {
    final choice = params['toolChoice'];
    if (choice is Map && choice['type'] == 'tool') {
      return choice['name']?.toString();
    }
    return null;
  }
}
