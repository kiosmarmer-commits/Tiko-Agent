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
/// Bukti instantiasi dipindai dari source (Dart tidak punya reflection);
/// komentar satu-baris penuh dihapus lebih dulu agar contoh doc comment
/// tidak dihitung:
/// - lintas file: ada `\bNamaTool(` di file produksi yang **bisa melihat**
///   file definisi — yaitu file yang meng-import/mengekspor file definisi
///   secara langsung maupun transitif (graph import, lihat
///   [_computeImporters]) dan file itu sendiri tidak mendeklarasikan kelas
///   bernama sama; atau
/// - se-file: ada `NamaTool(` dalam konteks pemanggilan (setelah `=`,
///   `return`, `=>`, `(`, `[`, `,`, `:`, `)`, `await`, `throw`) — deklarasi
///   konstruktor primer (di awal member) tidak dihitung sebagai pemakaian.
///
/// Syarat "bisa melihat" penting untuk nama kelas duplikat: dua file boleh
/// mendefinisikan kelas bernama sama (satu wired, satu mati). Bukti
/// `NamaTool(` hanya sah bila berasal dari file yang benar-benar meng-import
/// file definisi tersebut — persis seperti resolusi simbol Dart.
void main() {
  final root = _findRepoRoot();
  final toolSources = _dartFiles('${root.path}/packages/agent_tools/lib');
  final productionSources = <String, String>{
    for (final dir in _productionDirs(root)) ..._dartFiles(dir),
  };
  final importers = _computeImporters(productionSources, root.path);

  final toolClasses = <String, Set<String>>{};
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
      toolClasses.putIfAbsent(name, () => {}).add(entry.key);
      if (RegExp(r'(?:abstract|sealed)\s+class\s+' + name + r'\b')
          .hasMatch(src)) {
        abstractClasses.add(name);
      }
    }
  }

  group('kontrak wiring tool agent_tools', () {
    test('setiap definisi kelas Tool ter-bukti dikonstruksi di kode produksi',
        () {
      final dead = <String, List<String>>{};
      for (final name in toolClasses.keys) {
        if (abstractClasses.contains(name)) continue;
        for (final defFile in toolClasses[name]!) {
          if (_isWired(name, defFile, productionSources, importers)) continue;
          dead.putIfAbsent(name, () => []).add(defFile);
        }
      }
      final unexpected = dead.keys
          .where((n) => !_knownUnwired.containsKey(n))
          .toList()
        ..sort();
      expect(
        unexpected,
        isEmpty,
        reason: 'Definisi kelas Tool berikut tidak pernah dikonstruksi di '
            'kode produksi yang bisa melihatnya (import graph), sehingga '
            'model tidak akan pernah bisa memanggilnya — hapus file, '
            'ekspor+import yang benar lalu daftarkan di registry runtime, '
            'atau tambahkan ke _knownUnwired dengan alasan eksplisit: '
            '$dead',
      );
    });

    test('allowlist tidak menyimpan entri basi (kelas kini ter-wiring)',
        () {
      final stale = <String>[];
      for (final name in _knownUnwired.keys) {
        expect(toolClasses.containsKey(name), isTrue,
            reason: '$name ada di _knownUnwired tapi kelasnya sudah tidak '
                'ada di agent_tools — hapus entrinya');
        final anyWired = toolClasses[name]!.any(
          (f) => _isWired(name, f, productionSources, importers),
        );
        if (anyWired) {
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

/// Kelas Tool yang diketahui belum ter-wiring. Sejak triase parity Hermes
/// (PR tool-quality) daftar ini KOSONG: 12 kelas di-wiring lewat
/// `createExternalParityTools` (tiko_runtime), 10 kelas duplikat/superseded
/// dihapus (browserbase/browseruse/browser_cdp/browser_dialog/browser_vault/
/// firecrawl_browser, GitHub/DeepWiki/Linear MCP, CheckpointToolWrapper),
/// dan 4 file mati sisanya dihapus pada audit wiring 2026-12
/// (web_search_tool, progressive_skill_loader, audio_tools,
/// checkpoint_manager). Duplikat nama kelas kini terdeteksi per file
/// definisi via import graph, bukan per nama.
///
/// Entri baru di sini harus selalu disertai alasan eksplisit dan rencana
/// tindak lanjut (wiring atau hapus).
const Map<String, String> _knownUnwired = {};

bool _isWired(
  String name,
  String defFile,
  Map<String, String> sources,
  Map<String, Set<String>> importers,
) {
  final defSrc = sources[defFile] ?? '';
  final usageRe = RegExp(
    r'(?:=>|=|\breturn\b|\bawait\b|\bthrow\b|\(|\[|,|:|\))\s*\b' +
        name +
        r'\s*\(',
  );
  if (usageRe.hasMatch(defSrc)) return true;
  final classDeclRe = RegExp(r'\bclass\s+' + name + r'\b');
  return (importers[defFile] ?? const <String>{}).any(
    (f) {
      final src = sources[f] ?? '';
      if (classDeclRe.hasMatch(src)) return false;
      return RegExp(r'\b' + name + r'\s*\(').hasMatch(src);
    },
  );
}

/// Graph "siapa bisa melihat siapa": untuk tiap file produksi, parse
/// directive `import`/`export`/`part` (termasuk baris lanjutan conditional
/// export `if (dart.library.*) '...'`), resolve URI relative dan
/// `package:`, lalu hitung closure terbalik — `hasil[target]` = semua file
/// yang memiliki jalur referensi menuju `target`. File yang tidak dicapai
/// file manapun tidak mungkin simbolnya dipakai lintas file.
Map<String, Set<String>> _computeImporters(
  Map<String, String> sources,
  String rootPath,
) {
  final dirRe = RegExp(
    r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''',
    multiLine: true,
  );
  final condRe = RegExp(r'''if\s*\([^)]*\)\s*['"]([^'"]+\.dart)['"]''');
  String? resolve(String importer, String uri) {
    if (uri.startsWith('dart:')) return null;
    if (uri.startsWith('package:')) {
      final rest = uri.substring('package:'.length);
      final slash = rest.indexOf('/');
      if (slash <= 0) return null;
      final pkg = rest.substring(0, slash);
      final path = rest.substring(slash + 1);
      for (final base in ['packages', 'apps']) {
        final cand = '$rootPath/$base/$pkg/lib/$path';
        if (sources.containsKey(cand)) return cand;
      }
      return null;
    }
    final segs = <String>[
      ...importer.split('/')..removeLast(),
      ...uri.split('/'),
    ];
    final out = <String>[];
    for (final part in segs) {
      if (part == '.' || part.isEmpty) continue;
      if (part == '..') {
        if (out.isNotEmpty) out.removeLast();
        continue;
      }
      out.add(part);
    }
    var joined = out.join('/');
    if (importer.startsWith('/') && !joined.startsWith('/')) {
      joined = '/$joined';
    }
    return sources.containsKey(joined) ? joined : null;
  }

  final rev = <String, Set<String>>{};
  for (final e in sources.entries) {
    final targets = <String>{
      for (final m in dirRe.allMatches(e.value))
        if (resolve(e.key, m.group(1)!) case final t?) t,
      for (final m in condRe.allMatches(e.value))
        if (resolve(e.key, m.group(1)!) case final t?) t,
    };
    for (final t in targets) {
      rev.putIfAbsent(t, () => {}).add(e.key);
    }
  }

  final importers = <String, Set<String>>{};
  for (final target in rev.keys) {
    final seen = <String>{};
    final queue = <String>[target];
    while (queue.isNotEmpty) {
      final cur = queue.removeLast();
      for (final f in rev[cur] ?? const <String>{}) {
        if (seen.add(f)) queue.add(f);
      }
    }
    seen.remove(target);
    importers[target] = seen;
  }
  return importers;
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
    out[f.path] = _stripFullLineComments(f.readAsStringSync());
  }
  return out;
}

/// Hapus komentar yang menguasai satu baris penuh (`//`, `///`, `/* */`)
/// supaya contoh di doc comment tidak dihitung sebagai bukti pemakaian.
/// Komentar di belakang kode dibiarkan — murah dan cukup untuk heuristik.
String _stripFullLineComments(String src) {
  final lineRe = RegExp(r'^[ \t]*(?://.*|/\*.*\*/)[ \t]*$', multiLine: true);
  final blockRe = RegExp(r'^[ \t]*/\*.*?\*/[ \t]*$', multiLine: true, dotAll: true);
  return src.replaceAll(blockRe, '').replaceAll(lineRe, '');
}
