/// Release-channel self-update — `tiko update` untuk instalasi binary tanpa
/// git clone. Berbeda dengan [runSelfUpdate] (mode source yang compile dari
/// repo): modul ini mengunduh biner langsung dari GitHub release, memverifikasi
/// SHA256 (dan provenance opsional), lalu install atomik dengan rollback.
///
/// Kontrak keamanan:
/// - Semua unduhan diverifikasi checksum SEBELUM menyentuh biner terpasang.
/// - Never-raises: kegagalan apa pun mengembalikan [ReleaseUpdateReport] dengan
///   `ok: false` + `error` jujur; biner lama tetap utuh.
/// - ESTOP di-engage sebelum mutasi dan di-release pada setiap jalur keluar.
/// - Update hanya jalan saat user explicitly menjalankan `tiko update`;
///   tidak ada auto-update diam-diam di latar belakang.
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:tiko/self_update.dart';
import 'package:tiko_runtime/tiko_runtime.dart';

const kReleaseRepo = 'kiosmarmer-commits/Tiko-Agent';
const kDefaultApiBase = 'https://api.github.com';

/// Timeout unduhan per file (release asset bisa besar).
const _downloadTimeout = Duration(minutes: 5);

/// Timeout smoke test biner staged/terpasang.
const _smokeTimeout = Duration(seconds: 30);

/// Artifact release untuk platform; null berarti fail-closed (tidak didukung).
({String tiko, String agentd, String binExt})? releaseArtifactsFor(
  String os,
  String arch,
) {
  final normalizedOs = os.toLowerCase();
  final normalizedArch = _normArch(arch);
  if (normalizedOs == 'linux' && normalizedArch == 'x64') {
    return (
      tiko: 'tiko-linux-x64',
      agentd: 'agentd-linux-x64',
      binExt: '',
    );
  }
  if (normalizedOs == 'macos' && normalizedArch == 'arm64') {
    return (
      tiko: 'tiko-darwin-arm64',
      agentd: 'agentd-darwin-arm64',
      binExt: '',
    );
  }
  if (normalizedOs == 'windows' && normalizedArch == 'x64') {
    return (
      tiko: 'tiko-windows-x64.exe',
      agentd: 'agentd-windows-x64.exe',
      binExt: '.exe',
    );
  }
  return null;
}

/// Laporan akhir release update — jujur dan serializable.
class ReleaseUpdateReport {
  const ReleaseUpdateReport({
    required this.ok,
    this.upToDate = false,
    this.dryRun = false,
    this.tag,
    this.installed = const [],
    this.webDir,
    this.log = const [],
    this.error,
  });

  final bool ok;
  final bool upToDate;
  final bool dryRun;
  final String? tag;
  final List<String> installed;
  final String? webDir;
  final List<String> log;
  final String? error;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        'up_to_date': upToDate,
        'dry_run': dryRun,
        if (tag != null) 'tag': tag,
        'installed': installed,
        if (webDir != null) 'web_dir': webDir,
        if (error != null) 'error': error,
      };
}

String _normVersion(String v) => v.trim().replaceFirst(RegExp('^v'), '');

String _normArch(String a) {
  final v = a.toLowerCase();
  if (v == 'x86_64' || v == 'amd64' || v == 'x64') return 'x64';
  if (v == 'aarch64' || v == 'arm64') return 'arm64';
  return v;
}

/// Deteksi arsitektur host: `uname -m` di POSIX, env Windows; fallback x64.
/// Dart SDK tidak menyediakan getter arsitektur di [Platform].
String _detectArch() {
  if (Platform.isWindows) {
    final pa = Platform.environment['PROCESSOR_ARCHITECTURE'] ?? '';
    if (pa.toLowerCase().contains('arm')) return 'arm64';
    return 'x64';
  }
  try {
    final r = Process.runSync('uname', ['-m']);
    if (r.exitCode == 0) {
      final out = r.stdout.toString().trim();
      if (out.isNotEmpty) return out;
    }
  } catch (_) {} // best-effort: uname tidak selalu tersedia; fallback x64.
  return 'x64';
}

/// Ambil hash SHA256 dengan basename exact dari isi SHA256SUMS; null bila tidak
/// ada entri yang valid.
String? sha256EntryFor(String sumsContent, String name) {
  for (final line in sumsContent.split('\n')) {
    final parts = line.trim().split(RegExp(r'\s+'));
    if (parts.length < 2) continue;
    final hash = parts[0];
    var file = parts[1];
    if (file.startsWith('*')) file = file.substring(1);
    if (file == name &&
        hash.length == 64 &&
        RegExp(r'^[0-9a-fA-F]+$').hasMatch(hash)) {
      return hash;
    }
  }
  return null;
}

/// Unduh URL sebagai bytes; melempar [HttpException] bila status bukan 200.
/// HttpClient mengikuti redirect otomatis (asset release → CDN).
Future<List<int>> httpGetBytes(
  String url, {
  Map<String, String> headers = const {},
}) async {
  final client = HttpClient();
  try {
    final req = await client
        .getUrl(Uri.parse(url))
        .timeout(const Duration(seconds: 15));
    headers.forEach(req.headers.set);
    req.headers.set(HttpHeaders.userAgentHeader, 'tiko-release-update');
    final res = await req.close().timeout(_downloadTimeout);
    if (res.statusCode != HttpStatus.ok) {
      await res.drain<void>();
      throw HttpException('HTTP ${res.statusCode} untuk $url');
    }
    return await res.fold<List<int>>(<int>[], (b, d) => b..addAll(d));
  } finally {
    client.close(force: true);
  }
}

/// Ekstrak zip dengan proteksi path traversal (fail-closed per entry).
void extractZipSecure(File zip, String destDir) {
  final archive = ZipDecoder().decodeBytes(zip.readAsBytesSync());
  final root = p.normalize(p.absolute(destDir));
  for (final entry in archive.files) {
    final outPath = p.normalize(p.absolute(p.join(root, entry.name)));
    if (outPath != root && !p.isWithin(root, outPath)) {
      throw StateError('entry zip tidak aman: ${entry.name}');
    }
    if (entry.isFile) {
      final out = File(outPath)..createSync(recursive: true);
      out.writeAsBytesSync(entry.content as List<int>);
    }
  }
}

/// Jalankan release update end-to-end. Never-raises.
Future<ReleaseUpdateReport> runReleaseUpdate({
  required String dataDir,
  String? prefix,
  bool restart = true,
  bool dryRun = false,
  bool verifyProvenance = false,
  String repo = kReleaseRepo,
  String apiBase = kDefaultApiBase,
  String? os,
  String? arch,
  UpdateProcRunner runner = defaultUpdateProcRunner,
  Future<bool> Function()? isDaemonRunning,
  Future<bool> Function()? restartDaemon,
  void Function(String line)? onLog,
}) async {
  final log = <String>[];
  void say(String line) {
    log.add(line);
    onLog?.call(line);
  }

  final home = Platform.environment['HOME'];
  final installDir = (prefix != null && prefix.isNotEmpty)
      ? prefix
      : (home == null || home.isEmpty ? '' : '$home/.local/bin');
  if (installDir.isEmpty) {
    return ReleaseUpdateReport(
      ok: false,
      log: log,
      error: 'prefix tidak bisa ditentukan (HOME tidak ada; pakai --prefix)',
    );
  }

  final artifacts = releaseArtifactsFor(
    os ?? Platform.operatingSystem,
    arch ?? _detectArch(),
  );
  if (artifacts == null) {
    return ReleaseUpdateReport(
      ok: false,
      log: log,
      error: 'Platform ${os ?? Platform.operatingSystem}-'
          '${arch ?? _detectArch()} belum didukung release update',
    );
  }

  if (dryRun) {
    say('dry-run: release update ($repo, prefix $installDir):');
    for (final s in [
      'fetch release latest dari GitHub API',
      'unduh ${artifacts.tiko} + ${artifacts.agentd} + SHA256SUMS',
      'verifikasi SHA256 (+ provenance bila diminta)',
      'smoke test staged + install atomik dengan rollback',
      'opsional: unduh & ekstrak tiko-web-ui.zip',
      'restart daemon (bila sebelumnya berjalan)',
    ]) {
      say('  - $s');
    }
    return ReleaseUpdateReport(ok: true, dryRun: true, log: log);
  }

  final estop = Estop(dataDir);
  var estopEngagedByUpdate = false;

  // Setiap jalur keluar setelah ESTOP engaged wajib me-release-nya.
  ReleaseUpdateReport fail(String error, {String? tag}) {
    if (estopEngagedByUpdate) {
      estop.release();
      say('ESTOP released (abort).');
    }
    return ReleaseUpdateReport(ok: false, tag: tag, log: log, error: error);
  }

  try {
    // --- 1. Fetch release latest -------------------------------------------
    say('fetch release latest ($repo)...');
    final releaseBytes = await httpGetBytes(
      '$apiBase/repos/$repo/releases/latest',
      headers: {'Accept': 'application/vnd.github+json'},
    );
    final decoded =
        jsonDecode(utf8.decode(releaseBytes)) as Map<String, dynamic>;
    final tag = '${decoded['tag_name'] ?? ''}'.trim();
    if (tag.isEmpty) return fail('release latest tanpa tag_name');
    final assets = <String, String>{
      for (final a in (decoded['assets'] as List? ?? const []))
        if (a is Map &&
            a['name'] is String &&
            a['browser_download_url'] is String)
          a['name'] as String: a['browser_download_url'] as String,
    };
    for (final assetName in [
      artifacts.tiko,
      artifacts.agentd,
      'SHA256SUMS',
    ]) {
      if (!assets.containsKey(assetName)) {
        return fail('asset $assetName tidak ada di release $tag', tag: tag);
      }
    }
    say('release $tag terdeteksi (${assets.length} asset).');

    // --- 2. Up-to-date check ------------------------------------------------
    final binTiko = 'tiko${artifacts.binExt}';
    final binAgentd = 'agentd${artifacts.binExt}';
    final installedTiko = File(p.join(installDir, binTiko));
    if (installedTiko.existsSync()) {
      try {
        final v = await runner(
          installedTiko.path,
          ['version'],
          timeout: _smokeTimeout,
        );
        final current = v.stdout.trim();
        if (current.isNotEmpty && current.contains(_normVersion(tag))) {
          say('sudah terbaru ($tag); tidak ada yang di-update.');
          return ReleaseUpdateReport(
            ok: true,
            upToDate: true,
            tag: tag,
            log: log,
          );
        }
      } catch (_) {
        say('versi biner terpasang tidak terbaca; lanjut update.');
      }
    }

    // --- 3. ESTOP ------------------------------------------------------------
    if (!estop.isEngaged()) {
      estop.engage('self-update-release');
      estopEngagedByUpdate = true;
      say('ESTOP engaged (reason=self-update-release).');
    }

    // --- 4. Unduh -------------------------------------------------------------
    final tmp = await Directory.systemTemp.createTemp('tiko-release-update');
    final filesByName = <String, File>{};
    Future<void> downloadAsset(String name) async {
      final bytes = await httpGetBytes(assets[name]!);
      final f = File(p.join(tmp.path, name));
      await f.writeAsBytes(bytes, flush: true);
      filesByName[name] = f;
    }

    await downloadAsset(artifacts.tiko);
    await downloadAsset(artifacts.agentd);
    await downloadAsset('SHA256SUMS');
    final sums = await filesByName['SHA256SUMS']!.readAsString();

    // --- 5. Verifikasi SHA256 exact ------------------------------------------
    for (final name in [artifacts.tiko, artifacts.agentd]) {
      final expected = sha256EntryFor(sums, name);
      if (expected == null) {
        return fail(
          'SHA256SUMS harus memuat satu entri exact untuk $name',
          tag: tag,
        );
      }
      final actual = sha256
          .convert(await filesByName[name]!.readAsBytes())
          .toString()
          .toLowerCase();
      if (actual != expected.toLowerCase()) {
        return fail(
          'verifikasi SHA256 gagal untuk $name; unduhan dibatalkan',
          tag: tag,
        );
      }
    }
    say('SHA256 terverifikasi untuk tiko dan agentd.');

    // --- 6. Provenance opsional ----------------------------------------------
    if (verifyProvenance) {
      for (final name in [artifacts.tiko, artifacts.agentd]) {
        final bundleName = '$name.attestation.jsonl';
        if (!assets.containsKey(bundleName)) {
          return fail(
            'bundle provenance $bundleName tidak ada di release',
            tag: tag,
          );
        }
        await downloadAsset(bundleName);
        final result = await runner(
          'gh',
          [
            'attestation',
            'verify',
            filesByName[name]!.path,
            '--repo',
            repo,
            '--bundle',
            filesByName[bundleName]!.path,
            '--signer-repo',
            repo,
            '--signer-workflow',
            '$repo/.github/workflows/release.yml',
          ],
          timeout: const Duration(seconds: 60),
        );
        if (result.exitCode != 0) {
          return fail(
            'verifikasi provenance gagal untuk $name: ${result.stderr}',
            tag: tag,
          );
        }
      }
      say('Provenance SLSA terverifikasi.');
    }

    // --- 7. Stage + smoke test ------------------------------------------------
    final binDir = Directory(installDir);
    if (!binDir.existsSync()) binDir.createSync(recursive: true);
    final stageDir = Directory('${binDir.path}/.release-stage');
    if (!stageDir.existsSync()) stageDir.createSync(recursive: true);
    final stagedTiko = File('${stageDir.path}/$binTiko');
    final stagedAgentd = File('${stageDir.path}/$binAgentd');
    await stagedTiko.writeAsBytes(
      await filesByName[artifacts.tiko]!.readAsBytes(),
      flush: true,
    );
    await stagedAgentd.writeAsBytes(
      await filesByName[artifacts.agentd]!.readAsBytes(),
      flush: true,
    );
    if (!Platform.isWindows) {
      Process.runSync('chmod', ['+x', stagedTiko.path, stagedAgentd.path]);
    }
    for (final smoke in [
      (exe: stagedTiko.path, args: ['version']),
      (exe: stagedAgentd.path, args: ['--help']),
    ]) {
      final r = await runner(smoke.exe, smoke.args, timeout: _smokeTimeout);
      if (r.exitCode != 0) {
        return fail('smoke test staged ${smoke.exe} gagal (exit ${r.exitCode})',
            tag: tag);
      }
    }

    // --- 8. Install atomik dengan rollback ------------------------------------
    final backupDir = Directory('${binDir.path}/.release-backup');
    if (!backupDir.existsSync()) backupDir.createSync(recursive: true);
    final installed = <String>[];
    try {
      for (final name in [binTiko, binAgentd]) {
        final dst = File('${binDir.path}/$name');
        if (dst.existsSync()) {
          await dst.copy('${backupDir.path}/$name');
        }
        await File('${stageDir.path}/$name').rename(dst.path);
        installed.add(dst.path);
      }
    } catch (e) {
      // Rollback: kembalikan backup bila ada, hapus yang baru dipasang.
      for (final name in [binTiko, binAgentd]) {
        final backup = File('${backupDir.path}/$name');
        final dst = File('${binDir.path}/$name');
        if (backup.existsSync()) {
          await backup.copy(dst.path);
        } else if (installed.contains(dst.path)) {
          await dst.delete();
        }
      }
      return fail('install atomik gagal, rollback dilakukan: $e', tag: tag);
    }
    for (final name in [binTiko, binAgentd]) {
      final r = await runner(
        '${binDir.path}/$name',
        [name == binTiko ? 'version' : '--help'],
        timeout: _smokeTimeout,
      );
      if (r.exitCode != 0) {
        return fail('smoke test binary terpasang $name gagal', tag: tag);
      }
    }
    say('Terpasang di ${binDir.path}/$binTiko dan ${binDir.path}/$binAgentd.');

    // --- 9. Web UI opsional (fail-soft) ---------------------------------------
    String? webDir;
    const webZip = 'tiko-web-ui.zip';
    if (assets.containsKey(webZip)) {
      try {
        await downloadAsset(webZip);
        final expected = sha256EntryFor(sums, webZip);
        final actual = sha256
            .convert(await filesByName[webZip]!.readAsBytes())
            .toString()
            .toLowerCase();
        if (expected == null || actual != expected.toLowerCase()) {
          say('Catatan: checksum $webZip tidak valid; Web UI dilewati.');
        } else {
          webDir = p.normalize(p.join(installDir, '..', 'share', 'tiko-web'));
          extractZipSecure(filesByName[webZip]!, webDir);
          say('Web UI terpasang di $webDir.');
          say('Aktifkan: export WEB_ROOT="$webDir/apps/agent_flutter/build/web" '
              '&& tiko daemon restart');
        }
      } catch (e) {
        say('Catatan: unduhan/ekstraksi $webZip gagal ($e); '
            'biner tetap terpasang.');
      }
    }

    // --- 10. Restart daemon + release ESTOP -----------------------------------
    if (restart && isDaemonRunning != null && restartDaemon != null) {
      try {
        if (await isDaemonRunning()) {
          final restarted = await restartDaemon();
          say(restarted
              ? 'daemon restarted.'
              : 'restart daemon GAGAL — jalankan manual: tiko daemon restart');
        }
      } catch (e) {
        say('restart daemon error (diabaikan): $e');
      }
    }

    if (estopEngagedByUpdate) {
      estop.release();
      say('ESTOP released.');
    }
    return ReleaseUpdateReport(
      ok: true,
      tag: tag,
      installed: installed,
      webDir: webDir,
      log: log,
    );
  } catch (e) {
    return fail('release update gagal: $e');
  }
}
