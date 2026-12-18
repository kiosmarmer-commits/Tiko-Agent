library;

import 'dart:io';

int _tmpSeq = 0;

/// R5 config migrations (docs/26 §6): framework versi skema `agent.yaml`.
///
/// - Config tanpa `schema_version:` = versi 0 (config lama pra-skema).
/// - Config dengan `schema_version:` lebih baru dari [configSchemaVersion]
///   ditolak (fail-closed) — runtime tidak pernah menebak arti field yang
///   belum dikenalnya.
/// - Migrasi berjalan berurutan v(n-1)→v(n) dan menulis ulang file secara
///   atomik (tmp + rename) sebelum parse, sehingga seluruh loader (runtime,
///   ConfigStore, GUI) selalu melihat skema terkini.
///
/// Menambah migrasi baru: naikkan [configSchemaVersion], tambahkan step di
/// [_steps], dan buat transformasi teks murni (deterministik, idempoten).

/// Versi skema config tertinggi yang dikenal runtime ini.
const int configSchemaVersion = 1;

/// Baca `schema_version:` top-level; null bila absen ATAU nilainya bukan
/// angka (diperlakukan versi 0 — migrasi akan mengganti barisnya, bukan
/// menambah duplikat yang membuat parser YAML gagal).
int? readConfigSchemaVersion(String text) {
  final m = RegExp(
    r'^schema_version:\s*(\S+)\s*$',
    multiLine: true,
  ).firstMatch(text);
  if (m == null) return null;
  return int.tryParse(m.group(1)!);
}

/// Terapkan migrasi berurutan sampai [configSchemaVersion].
/// Mengembalikan `(teks baru, nama migrasi yang diterapkan)`, atau null
/// bila config lebih baru dari skema yang dikenal (fail-closed).
(String, List<String>)? migrateConfigYaml(String text) {
  final current = readConfigSchemaVersion(text) ?? 0;
  if (current > configSchemaVersion) return null;
  var out = text;
  final applied = <String>[];
  for (var v = current + 1; v <= configSchemaVersion; v++) {
    final step = _steps[v];
    if (step == null) continue;
    out = step(out);
    applied.add('v$v');
  }
  return (out, applied);
}

/// Migrasi file config di tempat (atomik via tmp + rename). Mengembalikan
/// daftar migrasi yang diterapkan (kosong = tidak ada perubahan). Melempar
/// [StateError] bila config lebih baru dari runtime.
List<String> migrateConfigFile(String path) {
  final f = File(path);
  if (!f.existsSync()) return const [];
  final text = f.readAsStringSync();
  final result = migrateConfigYaml(text);
  if (result == null) {
    throw StateError(
      'config schema_version lebih baru dari runtime '
      '(didukung <= $configSchemaVersion)',
    );
  }
  final (migrated, applied) = result;
  if (applied.isEmpty) return applied;
  final tmp = File('$path.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp');
  tmp.writeAsStringSync(migrated);
  tmp.renameSync(path);
  return applied;
}

final Map<int, String Function(String)> _steps = {
  1: _toV1,
};

/// v0 → v1: tandai versi skema pada config lama. `TikoConfig.parse`
/// mengabaikan key yang tidak dikenal sehingga penambahan key aman.
/// Baris `schema_version:` lama yang rusak (bukan angka) DIGANTI, bukan
/// diduplikasi — key duplikat membuat parser YAML menolak seluruh config.
String _toV1(String text) {
  if (readConfigSchemaVersion(text) != null) return text;
  final existing = RegExp(r'^schema_version:.*$', multiLine: true);
  if (existing.hasMatch(text)) {
    return text.replaceFirstMapped(existing, (_) => 'schema_version: 1');
  }
  final nl = text.isEmpty || text.endsWith('\n') ? '' : '\n';
  return '$text${nl}schema_version: 1\n';
}
