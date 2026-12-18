/// Fase 50 — cache lintas-instansi tool buatan (`made_*`).
///
/// Gap audit 2026-12: ToolMakerPipeline (Fase 37) meng-install tool hasil
/// maker hanya di memori registry instance saat itu, dan ToolPackage (Fase
/// 45) export/import manual. Belum ada **cache otomatis**: tool yang sudah
/// lolos contract tests sekali seharusnya bisa dipakai ulang instance
/// berikutnya tanpa memanggil LLM maker lagi (prinsip LATM: caching
/// lintas-invokasi).
///
/// Kontrak fail-closed (warisan ToolPackageManifest):
/// - Manifest disimpan dengan checksum sha256 atas payload kanonik; load
///   dengan checksum salah → DITOLAK (tidak ada instalasi).
/// - Instalasi ulang WAJIB menjalankan contract tests via [ToolForge];
///   sandbox tidak ada / test gagal → tool di-skip, bukan di-install.
/// - Never-raises: semua operasi mengembalikan laporan jujur; kegagalan
///   disk best-effort.
library;

import 'dart:convert';
import 'dart:io';

import 'package:agent_tools/agent_tools.dart';

import 'tool_package.dart';

int _tmpSeq = 0;

/// Laporan simpan cache.
class ForgedToolCacheSaveReport {
  const ForgedToolCacheSaveReport({
    required this.ok,
    required this.saved,
    this.error,
  });

  final bool ok;
  final int saved;
  final String? error;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        'saved': saved,
        if (error != null) 'error': error,
      };
}

/// Laporan muat cache ke registry.
class ForgedToolCacheLoadReport {
  const ForgedToolCacheLoadReport({
    required this.ok,
    required this.installed,
    required this.skippedExisting,
    required this.skippedFailed,
    this.missing = false,
    this.checksumError,
    this.error,
  });

  final bool ok;
  final List<String> installed;
  final List<String> skippedExisting;
  final Map<String, String> skippedFailed;
  final bool missing;
  final String? checksumError;
  final String? error;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        'installed': installed,
        'skipped_existing': skippedExisting,
        'skipped_failed': skippedFailed,
        if (missing) 'missing': true,
        if (checksumError != null) 'checksum_error': checksumError,
        if (error != null) 'error': error,
      };
}

/// Cache `made_*` tools dalam satu manifest ber-checksum per direktori data
/// (mis. `data/forged_tool_cache/manifest.json`).
class ForgedToolCache {
  ForgedToolCache({
    required this.dir,
    ToolPackager packager = const ToolPackager(),
  }) : _packager = packager;

  final String dir;
  final ToolPackager _packager;

  File get _manifestFile {
    final d = Directory(dir);
    if (!d.existsSync()) d.createSync(recursive: true);
    return File('${d.path}/manifest.json');
  }

  /// Baca manifest cache; null bila tidak ada/korup/checksum salah.
  Map<String, dynamic>? readManifest() {
    try {
      final f = _manifestFile;
      if (!f.existsSync()) return null;
      final json = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      final err = _packager.verifyManifest(json);
      if (err != null) return null;
      return json;
    } catch (_) {
      return null;
    }
  }

  /// Simpan daftar def tool `made_*` sebagai manifest ber-checksum.
  /// Best-effort; nama yang tidak ber-pola `made_` ditolak (fail-closed).
  ForgedToolCacheSaveReport saveInstalled(
    List<ForgedToolDef> defs, {
    String version = '1',
  }) {
    final filtered = [
      for (final d in defs)
        if (RegExp(r'^made_[a-z0-9_]{1,40}$').hasMatch(d.name)) d,
    ];
    if (filtered.isEmpty) {
      return const ForgedToolCacheSaveReport(ok: true, saved: 0);
    }
    try {
      final manifest = _packager.export(
        id: 'forged-tool-cache',
        name: 'forged-tool-cache',
        version: version,
        defs: filtered,
      );
      final f = _manifestFile;
      final tmp = File('${f.path}.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp');
      tmp.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(manifest.toJson()),
        flush: true,
      );
      tmp.renameSync(f.path);
      return ForgedToolCacheSaveReport(ok: true, saved: filtered.length);
    } catch (e) {
      return ForgedToolCacheSaveReport(
        ok: false,
        saved: 0,
        error: 'gagal menyimpan manifest cache: $e',
      );
    }
  }

  /// Muat manifest cache dan install ulang tool yang lolos contract tests.
  /// - manifest tidak ada → laporan `missing: true` tanpa checksumError
  ///   (kondisi normal untuk instance baru).
  /// - manifest korup / checksum salah → checksumError terisi (fail-closed).
  /// - def sudah terdaftar → skippedExisting.
  /// - contract tests gagal / sandbox tidak ada (runTests ≠ null) →
  ///   skippedFailed (fail-closed, TIDAK di-install).
  /// - install dipanggil hanya untuk def yang lolos semua verifikasi.
  Future<ForgedToolCacheLoadReport> loadInto({
    required bool Function(String name) hasTool,
    required Future<String?> Function(ForgedToolDef def) runTests,
    required bool Function(ForgedToolDef def) install,
  }) async {
    final manifest = readManifest();
    if (manifest == null) {
      final f = _manifestFile;
      final absent = !f.existsSync();
      return ForgedToolCacheLoadReport(
        ok: false,
        installed: [],
        skippedExisting: [],
        skippedFailed: {},
        missing: absent,
        checksumError: absent ? null : 'manifest korup / checksum salah',
      );
    }
    final defs = _packager.defsFromManifest(manifest);
    final installed = <String>[];
    final skippedExisting = <String>[];
    final skippedFailed = <String, String>{};
    for (final def in defs) {
      if (hasTool(def.name)) {
        skippedExisting.add(def.name);
        continue;
      }
      final failure = await runTests(def);
      if (failure != null) {
        skippedFailed[def.name] = failure;
        continue;
      }
      if (install(def)) {
        installed.add(def.name);
      } else {
        skippedFailed[def.name] = 'nama tool sudah terpakai';
      }
    }
    return ForgedToolCacheLoadReport(
      ok: true,
      installed: installed,
      skippedExisting: skippedExisting,
      skippedFailed: skippedFailed,
    );
  }
}
