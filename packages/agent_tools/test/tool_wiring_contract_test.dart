import 'dart:io';

import 'package:test/test.dart';

/// Kontrak wiring tool (anti-regresi): setiap kelas publik `implements Tool`
/// di `packages/agent_tools/lib` harus ter-bukti dikonstruksi di kode
/// produksi (packages/*/lib, apps/*/lib, apps/*/bin) — baik langsung maupun
/// lewat factory se-file (pola `createBuiltinTools`, `createPrediksiTools`,
/// `ScriptToolRunner.loadAll`). Kelas yang tidak dikonstruksi di mana pun
/// tidak akan pernah bisa dipanggil model dan wajib terdaftar eksplisit di
/// [_knownUnwired] beserta alasannya.
///
/// Ini melengkapi gerbang anti-regresi PR #340: tool baru bisa lolos
/// `analyze` + test tapi terlupa didaftarkan di registry runtime.
///
/// Bukti instantiasi dipindai dari source (Dark tidak punya reflection):
/// - lintas file: ada `\bNamaTool(` di file produksi lain, atau
/// - se-file: ada `NamaTool(` di file definisi di luar deklarasi konstruktor
///   primer dan `factory NamaTool(`.
void main() {
  final root = _findRepoRoot();
  final toolSources = _dartFiles('${root.path}/packages/agent_tools/lib');
  final productionSources = <String, String>{
    for (final dir in _productionDirs(root)) ..._dartFiles(dir),
  };

  final toolClasses = <String, String>{};
  final abstractClasses = <String>{};
  for (final entry in toolSources.entries) {
    final src = entry.value;
    for (final m in RegExp(r'\bclass\s+([A-Za-z_][A-Za-z0-9_]*)')
        .allMatches(src)) {
      final name = m.group(1)!;
      final window =
          src.substring(m.start, m.start + 400 > src.length
              ? src.length
              : m.start + 400);
      final isTool = RegExp(r'\bimplements\s+[^{]*\bTool\b').hasMatch(window) ||
          RegExp(r'\bextends\s+\w*Tool\b').hasMatch(window);
      if (!isTool) continue;
      toolClasses[name] = entry.key;
      if (RegExp(r'(?:abstract|sealed)\s+class\s+' + name + r'\b')
          .hasMatch(src)) {
        abstractClasses.add(name);
      }
    }
  }

  group('kontrak wiring tool agent_tools', () {
    test('kelas Tool yang tidak dikonstruksi hanya yang di allowlist',
        () {
      final unwired = <String>[];
      for (final name in toolClasses.keys) {
        if (abstractClasses.contains(name)) continue;
        if (_isWired(name, toolClasses[name]!, productionSources)) continue;
        unwired.add(name);
      }

      final unexpected =
          unwired.where((n) => !_knownUnwired.containsKey(n)).toList();
      expect(
        unexpected,
        isEmpty,
        reason: 'Kelas Tool berikut tidak pernah dikonstruksi di kode '
            'produksi sehingga model tidak akan pernah bisa memanggilnya. '
            'Daftarkan di registry runtime, atau tambahkan ke _knownUnwired '
            'dengan alasan eksplisit: $unexpected',
      );
    });

    test('allowlist tidak menyimpan entri basi (kelas kini ter-wiring)',
        () {
      final stale = <String>[];
      for (final name in _knownUnwired.keys) {
        expect(toolClasses.containsKey(name), isTrue,
            reason: '$name ada di _knownUnwired tapi kelasnya sudah tidak '
                'ada di agent_tools — hapus entrinya');
        if (_isWired(name, toolClasses[name]!, productionSources)) {
          stale.add(name);
        }
      }
      expect(
        stale,
        isEmpty,
        reason: 'Kelas berikut sudah ter-wiring — hapus dari _knownUnwired: '
            '$stale',
      );
    });
  });
}

/// Kelas Tool yang diketahui belum ter-wiring (status quo, bukan regresi).
/// Setiap entri wajib punya alasan; entri yang sudah ter-wiring wajib
/// dihapus (lihat test kedua).
const Map<String, String> _knownUnwired = {
  // Backend browser alternatif — belum terhubung ke selector BrowserTool.
  'BrowserCdpTool': 'backend browser CDP, belum di-wiring ke selector',
  'BrowserDialogTool': 'backend browser dialog, belum di-wiring',
  'BrowserUseTool': 'backend browser-use, belum di-wiring',
  'BrowserVaultTool': 'backend browser vault, belum di-wiring',
  'BrowserbaseTool': 'backend browserbase (cloud), belum di-wiring',
  'CamofoxBrowserTool': 'backend camofox, belum di-wiring',
  'LightpandaBrowserTool': 'backend lightpanda, belum di-wiring',
  'FirecrawlBrowserTool': 'backend firecrawl browser, belum di-wiring',
  'FirecrawlAnyDocTool': 'backend firecrawl anydoc, belum di-wiring',
  'FileBrowserTool': 'backend file browser, belum di-wiring',
  'NousPortalBrowserTool': 'backend nous portal browser, belum di-wiring',
  // Klien MCP khusus layanan — belum diregistrasi di registry runtime.
  'GitHubMcpTool': 'klien MCP GitHub, belum diregistrasi',
  'DeepWikiMcpTool': 'klien MCP DeepWiki, belum diregistrasi',
  'LinearMcpTool': 'klien MCP Linear, belum diregistrasi',
  // Integrasi observability layanan eksternal — belum diregistrasi.
  'AlibabaObservabilityTool': 'observability Alibaba Cloud, belum diregistrasi',
  'LangfuseTool': 'observability Langfuse, belum diregistrasi',
  'HermesCloudTool': 'observability Hermes Cloud, belum diregistrasi',
  'HermesTelemetryTool': 'telemetri Hermes, belum diregistrasi',
  'TraceverseOtelTool': 'observability OTel Traceverse, belum diregistrasi',
  // Lainnya.
  'SessionLensTool': 'inspeksi trajectory sesi, belum diregistrasi',
  'TermuxTool': 'eksekusi Android Termux, belum diregistrasi',
  'CheckpointToolWrapper': 'wrapper checkpoint, belum dipakai dekorator',
};

bool _isWired(
  String name,
  String defFile,
  Map<String, String> sources,
) {
  final defSrc = sources[defFile] ?? '';
  final declRe = RegExp(
    r'\bclass\s+' + name + r'\b[^{]*\{\s*(?:const\s+)?' + name + r'\s*\(',
    dotAll: true,
  );
  final declCount = declRe.allMatches(defSrc).length +
      RegExp(r'\bfactory\s+' + name + r'\s*\(').allMatches(defSrc).length;
  final ownMatches =
      RegExp(r'\b' + name + r'\s*\(').allMatches(defSrc).length;
  if (ownMatches > declCount) return true;
  return sources.entries.any(
    (e) =>
        e.key != defFile &&
        RegExp(r'\b' + name + r'\s*\(').hasMatch(e.value),
  );
}

List<String> _productionDirs(Directory root) => [
      for (final base in ['packages', 'apps'])
        for (final sub in Directory('${root.path}/$base').listSync())
          if (sub is Directory)
            '${sub.path}/lib',
      for (final sub in Directory('${root.path}/apps').listSync())
        if (sub is Directory) '${sub.path}/bin',
    ];

Directory _findRepoRoot() {
  var dir = Directory.current;
  while (true) {
    if (File('${dir.path}/pubspec.yaml').existsSync() &&
        Directory('${dir.path}/packages/agent_tools').existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('root repo (di atas packages/agent_tools) '
          'tidak ditemukan dari ${Directory.current.path}');
    }
    dir = parent;
  }
}

Map<String, String> _dartFiles(String dirPath) {
  final dir = Directory(dirPath);
  if (!dir.existsSync()) return const {};
  final out = <String, String>{};
  for (final f in dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))) {
    out[f.path] = f.readAsStringSync();
  }
  return out;
}
