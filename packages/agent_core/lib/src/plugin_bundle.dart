import 'dart:io';

import 'package:yaml/yaml.dart';

/// F4 (docs/36) — manifest paket plugin (paritas Codex plugin pack):
/// direktori `<workspace>/.tiko/plugins/<nama>/` berisi `.tiko-plugin.yaml`
/// yang mendeklarasikan skill, aturan hook event, dan referensi server MCP
/// milik paket. Loader runtime memvalidasi setiap entri (hook lewat
/// `HookRuleConfig.validateJson`, path skill dicek tetap di dalam bundle)
/// sehingga manifest tidak pernah menjadi jalur eksekusi buta.
///
/// Skema manifest:
/// ```yaml
/// name: research-pack        # wajib, string non-kosong
/// version: 1.2.0             # opsional
/// skills:                    # opsional, path dir relatif dalam bundle
///   - skills/deep-research
/// hooks:                     # opsional, skema sama dengan `hooks:` config
///   - event: session.titled
///     script: hooks/notify.sh
/// mcp:                       # opsional, skema sama dengan `mcp:` config
///   - id: bundle-files
///     type: stdio
///     command: ./server.sh
///     allow: ["*"]
/// ```
class PluginBundle {
  PluginBundle({
    required this.dir,
    required this.name,
    this.version,
    this.skills = const [],
    this.hooks = const [],
    this.mcp = const [],
  });

  /// Direktori bundle (tempat `.tiko-plugin.yaml` ditemukan).
  final String dir;

  /// Nama paket (wajib, string non-kosong).
  final String name;

  /// Versi paket (opsional).
  final String? version;

  /// Path direktori skill relatif di dalam bundle.
  final List<String> skills;

  /// Entri aturan hook (skema `hooks:` config) sebagai map generik.
  final List<Map<String, dynamic>> hooks;

  /// Referensi server MCP (skema `mcp:` config) sebagai map generik.
  final List<Map<String, dynamic>> mcp;

  /// Nama file manifest yang dicari di dalam direktori bundle.
  static const manifestFileName = '.tiko-plugin.yaml';

  /// Muat manifest dari [dir]. Return null bila manifest tidak ada atau
  /// bukan mapping. Melempar [FormatException] bila YAML tidak valid atau
  /// field wajib tidak memenuhi syarat — pemanggil (runtime) wajib
  /// menangkap dan mengobservasinya (fail-open per bundle).
  static PluginBundle? load(String dir) {
    final root = dir.endsWith('/')
        ? dir.substring(0, dir.length - 1)
        : dir;
    final file = File('${root}/$manifestFileName');
    if (!file.existsSync()) return null;
    final doc = loadYaml(file.readAsStringSync());
    if (doc is! YamlMap) return null;
    final dart = _toDart(doc) as Map<String, dynamic>;
    final name = dart['name'];
    if (name is! String || name.trim().isEmpty) {
      throw const FormatException(
          'manifest plugin butuh field `name` string non-kosong');
    }
    return PluginBundle(
      dir: root,
      name: name.trim(),
      version: dart['version'] is String ? dart['version'] as String : null,
      skills: _stringList(dart['skills']),
      hooks: _mapList(dart['hooks']),
      mcp: _mapList(dart['mcp']),
    );
  }

  static List<String> _stringList(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
  }

  static List<Map<String, dynamic>> _mapList(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>) item,
    ];
  }

  /// Konversi rekursif YamlMap/YamlList ke struktur Dart generik.
  static dynamic _toDart(Object? node) {
    if (node is YamlMap) {
      return <String, dynamic>{
        for (final entry in node.entries) '${entry.key}': _toDart(entry.value),
      };
    }
    if (node is YamlList) {
      return [for (final item in node) _toDart(item)];
    }
    return node;
  }
}
