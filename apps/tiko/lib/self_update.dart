/// V1 otonomi — `tiko update`: self-update repo + biner yang ber-ESTOP.
///
/// Alur (fail-closed, urutan dipilih agar biner lama tidak pernah rusak):
///
/// 1. **Precheck** — pastikan repo git valid dan branch terdeteksi. Working
///    tree kotor TIDAK lagi menolak update: perubahan tracked sementara
///    di-autostash oleh `git merge --autostash` dan dikembalikan sesudah
///    merge (file untracked seperti config/data tidak disentuh).
/// 2. **Deteksi branch + up-to-date** — HEAD sama dengan `origin/<branch>`
///    berarti sudah terbaru: tidak ada ESTOP, tidak ada compile (idempoten).
/// 3. **ESTOP** — engage sentinel `<dataDir>/ESTOP` (reason `self-update`)
///    SEBELUM mutasi apa pun agar scheduler/gateway menolak pekerjaan baru;
///    release di `finally` kecuali ESTOP sudah engaged sebelumnya.
/// 4. **Build semua dulu** — `pub get` + compile 3 biner ke `build/`; satu
///    langkah gagal → abort SEBELUM instalasi (biner terpasang tetap utuh).
/// 5. **Install aman** — lock cross-process mencegah update paralel; tiap
///    biner di-stage + chmod +x + smoke test STAGED sebelum binary lama
///    disentuh; install atomik dengan backup + rollback lintas biner;
///    smoke daemon loopback best-effort; hint PATH bila prefix belum di PATH.
/// 6. **Smoke test** — `<prefix>/<name> --help` per biner (timeout 30s).
/// 7. **Restart daemon** — hanya bila daemon tereksekusi jalan sebelum
///    update dan `--no-restart` tidak diset; restart via [DaemonManager]
///    milik pemanggil (di-inject agar modul tidak menggandakan state).
///
/// Kontrak: [runSelfUpdate] never-raises terhadap caller — semua kegagalan
/// jujur di [SelfUpdateReport.error]; `--dry-run` tidak menimbulkan efek
/// samping (tanpa ESTOP, tanpa fetch, tanpa tulis file).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:tiko_runtime/tiko_runtime.dart';

/// Nama biner hasil compile yang di-install ke prefix.
const kUpdateBinaries = ['tiko', 'agentd'];

/// Timeout tiap `dart compile exe` — compile AOT workspace besar bisa lama.
const _compileTimeout = Duration(minutes: 10);

/// Timeout perintah git/pub get/smoke.
const _shortTimeout = Duration(seconds: 120);

/// Hasil satu proses eksternal (bentuk minimal dari `ProcessResult`).
class UpdateProcOut {
  const UpdateProcOut({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
  });

  final int exitCode;
  final String stdout;
  final String stderr;
}

/// Runner proses eksternal yang di-inject (mudah di-mock di unit test).
typedef UpdateProcRunner = Future<UpdateProcOut> Function(
  String executable,
  List<String> argv, {
  String? workingDirectory,
  Duration? timeout,
});

/// Adapter default di atas `Process.run`; `ProcessException` (executable
/// hilang, mis. `dart` tidak ada) dilempar apa adanya dan diklasifikasi
/// [runSelfUpdate] menjadi error jujur.
Future<UpdateProcOut> defaultUpdateProcRunner(
  String executable,
  List<String> argv, {
  String? workingDirectory,
  Duration? timeout,
}) async {
  final r = await Process.run(
    executable,
    argv,
    workingDirectory: workingDirectory,
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  ).timeout(timeout ?? _shortTimeout);
  return UpdateProcOut(
    exitCode: r.exitCode,
    stdout: r.stdout.toString(),
    stderr: r.stderr.toString(),
  );
}

/// Opsi `tiko update`.
class UpdateArgs {
  const UpdateArgs({
    this.prefix,
    this.restart = true,
    this.dryRun = false,
  });

  /// Direktori instalasi biner; null = ikut `~/.local/bin` (default
  /// install.sh).
  final String? prefix;

  /// `--no-restart`: jangan restart daemon meski sebelumnya berjalan.
  final bool restart;

  /// `--dry-run`: cetak rencana saja, tanpa efek samping.
  final bool dryRun;
}

/// Parse argumen `tiko update`; null bila ada opsi tak dikenal (pesan
/// dilaporkan lewat [onUnknown], pemanggil men-set exit code).
UpdateArgs? parseUpdateArgs(
  List<String> args, {
  void Function(String message)? onUnknown,
}) {
  String? prefix;
  var restart = true;
  var dryRun = false;
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (a == '--prefix' && i + 1 < args.length) {
      prefix = args[++i];
    } else if (a == '--no-restart') {
      restart = false;
    } else if (a == '--dry-run') {
      dryRun = true;
    } else {
      onUnknown?.call('opsi tidak dikenal: $a');
      return null;
    }
  }
  return UpdateArgs(prefix: prefix, restart: restart, dryRun: dryRun);
}

/// Daftar langkah update (deterministik; dipakai `--dry-run` dan eksekusi).
List<String> buildUpdateStepLabels() => const [
      'git fetch origin',
      'git merge --ff-only --autostash origin/<branch>',
      'dart pub get',
      'dart compile exe apps/tiko/bin/tiko.dart -o build/tiko',
      'dart compile exe apps/agentd/bin/agentd.dart -o build/agentd',
      'smoke test staged + install atomik dengan rollback',
      'smoke test terpasang + daemon loopback (best-effort)',
      'build Web UI (bila Flutter SDK tersedia, fail-soft)',
      'restart daemon (bila sebelumnya berjalan)',
    ];

/// Laporan akhir `tiko update` — jujur dan serializable.
class SelfUpdateReport {
  const SelfUpdateReport({
    required this.ok,
    this.upToDate = false,
    this.dryRun = false,
    this.estopEngagedByUpdate = false,
    this.estopReleased = true,
    this.daemonRestarted = false,
    this.installed = const [],
    this.branch,
    this.log = const [],
    this.error,
  });

  final bool ok;

  /// True bila HEAD sudah sama dengan origin (tidak ada yang di-update).
  final bool upToDate;
  final bool dryRun;

  /// True bila update yang meng-engage ESTOP (bukan sudah engaged sebelumnya).
  final bool estopEngagedByUpdate;

  /// ESTOP masih engaged bila sudah engaged sebelum update (bukan milik
  /// update) atau release gagal — caller menampilkan status ini.
  final bool estopReleased;
  final bool daemonRestarted;
  final List<String> installed;
  final String? branch;
  final List<String> log;
  final String? error;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        'up_to_date': upToDate,
        'dry_run': dryRun,
        'estop_engaged_by_update': estopEngagedByUpdate,
        'estop_released': estopReleased,
        'daemon_restarted': daemonRestarted,
        'installed': installed,
        'branch': branch,
        if (error != null) 'error': error,
      };
}

/// Jalankan self-update end-to-end. Never-raises: kegagalan apa pun
/// mengembalikan [SelfUpdateReport] dengan `ok: false` + [error] jujur,
/// dan ESTOP di-release bila update sendiri yang meng-engage-nya.
Future<SelfUpdateReport> runSelfUpdate({
  required String repoRoot,
  required String dataDir,
  required UpdateProcRunner runner,
  String? prefix,
  bool restart = true,
  bool dryRun = false,
  Future<bool> Function()? isDaemonRunning,
  Future<bool> Function()? restartDaemon,
  void Function(String line)? onLog,
  Duration lockTimeout = const Duration(seconds: 5),
  bool daemonSmoke = false,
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
    return SelfUpdateReport(
      ok: false,
      log: log,
      error: 'prefix tidak bisa ditentukan (HOME tidak ada; pakai --prefix)',
    );
  }

  final estop = Estop(dataDir);
  var estopEngagedByUpdate = false;
  var estopStillEngaged = false;
  LockTicket? updateLock;

  try {
    // --- 1. Precheck repo ---------------------------------------------------
    final inRepo = await _run(
      runner,
      'git',
      ['rev-parse', '--is-inside-work-tree'],
      repoRoot,
      say,
    );
    if (inRepo == null || inRepo.exitCode != 0 || inRepo.stdout.trim() != 'true') {
      return SelfUpdateReport(
        ok: false,
        log: log,
        error: 'bukan repo git: $repoRoot (tiko update butuh clone source)',
      );
    }
    final branchOut = await _run(runner, 'git', ['rev-parse', '--abbrev-ref', 'HEAD'],
        repoRoot, say);
    final branch = branchOut?.stdout.trim();
    if (branch == null || branch.isEmpty || branch == 'HEAD') {
      return SelfUpdateReport(
        ok: false,
        log: log,
        error: 'gagal mendeteksi branch (detached HEAD?) — update dinolak',
      );
    }
    final dirty = await _run(runner, 'git', ['status', '--porcelain'], repoRoot, say);
    if (dirty == null || dirty.exitCode != 0) {
      return SelfUpdateReport(
        ok: false,
        branch: branch,
        log: log,
        error: 'git status gagal: ${dirty?.stderr.trim() ?? 'tidak ada output'}',
      );
    }
    if (dirty.stdout.trim().isNotEmpty) {
      say('working tree kotor terdeteksi — perubahan tracked sementara '
          'akan di-autostash oleh git merge dan dikembalikan sesudahnya '
          '(file untracked tidak ikut di-stash).');
    }

    if (dryRun) {
      say('dry-run: rencana langkah update (branch $branch → prefix $installDir):');
      for (final s in buildUpdateStepLabels()) {
        say('  - $s');
      }
      return SelfUpdateReport(
        ok: true,
        dryRun: true,
        branch: branch,
        log: log,
      );
    }

    // --- 2. Lock update: cegah dua proses update berjalan bersamaan --------
    try {
      updateLock = await CrossProcessLock(
        '$dataDir/tiko-update',
        timeout: lockTimeout,
      ).acquire();
    } on TimeoutException {
      return SelfUpdateReport(
        ok: false,
        branch: branch,
        log: log,
        error: 'update lain sedang berjalan (lock $dataDir/tiko-update.lock) — '
            'tunggu selesai lalu ulangi.',
      );
    }

    // --- 3. Up-to-date check (sebelum ESTOP supaya idempoten tanpa efek) ---
    say('fetch origin (branch $branch)...');
    final fetch = await _run(
      runner,
      'git',
      ['fetch', 'origin', branch],
      repoRoot,
      say,
      timeout: _shortTimeout,
    );
    if (fetch == null || fetch.exitCode != 0) {
      return SelfUpdateReport(
        ok: false,
        branch: branch,
        log: log,
        error: 'git fetch gagal: ${_tail(fetch?.stderr)}',
      );
    }
    final head = await _run(runner, 'git', ['rev-parse', 'HEAD'], repoRoot, say);
    final remote = await _run(
      runner,
      'git',
      ['rev-parse', 'origin/$branch'],
      repoRoot,
      say,
    );
    if (head == null || remote == null || head.exitCode != 0 || remote.exitCode != 0) {
      return SelfUpdateReport(
        ok: false,
        branch: branch,
        log: log,
        error: 'branch $branch tidak ada di origin (atau rev-parse gagal): '
            '${_tail(remote?.stderr)}',
      );
    }
    if (head.stdout.trim() == remote.stdout.trim()) {
      say('sudah terbaru (HEAD == origin/$branch); tidak ada yang perlu dibangun.');
      return SelfUpdateReport(ok: true, upToDate: true, branch: branch, log: log);
    }

    // --- 3. ESTOP ------------------------------------------------------------
    final wasEngaged = estop.isEngaged();
    if (!wasEngaged) {
      estop.engage('self-update');
      estopEngagedByUpdate = true;
      say('ESTOP engaged (reason=self-update) — pekerjaan baru ditahan.');
    } else {
      say('ESTOP sudah engaged sebelumnya — tidak diubah, juga tidak dilepas.');
    }

    // --- 4. ff-only merge (autostash: perubahan lokal sementara) --------
    final merge = await _run(
      runner,
      'git',
      ['merge', '--ff-only', '--autostash', 'origin/$branch'],
      repoRoot,
      say,
      timeout: _shortTimeout,
    );
    if (merge == null || merge.exitCode != 0) {
      return _abort(
        log,
        branch,
        estop,
        estopEngagedByUpdate,
        'git merge --ff-only gagal (branch lokal divergen, atau file '
            'untracked tertimpa update?) — tarik manual lalu ulangi. Bila '
            'autostash tertinggal: git stash list / git stash pop: '
            '${_tail(merge?.stderr)}',
      );
    }

    // --- 5. pub get + compile SEMUA dulu (abort sebelum install) -------------
    final pub = await _run(runner, 'dart', ['pub', 'get'], repoRoot, say);
    if (pub == null || pub.exitCode != 0) {
      return _abort(
        log,
        branch,
        estop,
        estopEngagedByUpdate,
        'dart pub get gagal: ${_tail(pub?.stderr)}',
      );
    }
    final builds = <String, String>{
      'tiko': 'apps/tiko/bin/tiko.dart',
      'agentd': 'apps/agentd/bin/agentd.dart',
    };
    final built = <String>[];
    for (final e in builds.entries) {
      final out = '$repoRoot/build/${e.key}';
      final c = await _run(
        runner,
        'dart',
        ['compile', 'exe', e.value, '-o', out],
        repoRoot,
        say,
        timeout: _compileTimeout,
      );
      if (c == null || c.exitCode != 0) {
        return _abort(
          log,
          branch,
          estop,
          estopEngagedByUpdate,
          'compile ${e.key} gagal — biner terpasang tidak disentuh: ${_tail(c?.stderr)}',
        );
      }
      if (!File('$out.exe').existsSync() && !File(out).existsSync()) {
        return _abort(
          log,
          branch,
          estop,
          estopEngagedByUpdate,
          'compile ${e.key} tidak menghasilkan biner di build/',
        );
      }
      built.add(e.key);
    }

    // --- 6. Stage + smoke staged + install atomik dengan rollback -----------
    final installDirIo = Directory(installDir);
    final backupDir = Directory('$installDir/.tiko-update-backup');
    try {
      if (!installDirIo.existsSync()) {
        installDirIo.createSync(recursive: true);
      }
      if (!backupDir.existsSync()) {
        backupDir.createSync(recursive: true);
      }
    } catch (e) {
      return _abort(
        log,
        branch,
        estop,
        estopEngagedByUpdate,
        'install/backup dir di $installDir tidak bisa dibuat: $e',
      );
    }

    // 6a. Stage + smoke test STAGED: binary lama belum disentuh sama sekali.
    final staged = <String, String>{};
    for (final name in built) {
      final src = File('$repoRoot/build/$name');
      final tmp = File('$installDir/.$name.tiko-update');
      try {
        if (tmp.existsSync()) tmp.deleteSync();
        src.copySync(tmp.path);
        await _makeExecutable(runner, tmp.path, repoRoot, say);
      } catch (e) {
        return _abort(
          log,
          branch,
          estop,
          estopEngagedByUpdate,
          'stage $name gagal (binary lama aman): $e',
        );
      }
      final smoke = await _run(
        runner,
        tmp.path,
        ['--help'],
        repoRoot,
        say,
        timeout: const Duration(seconds: 30),
      );
      if (smoke == null || smoke.exitCode != 0) {
        return _abort(
          log,
          branch,
          estop,
          estopEngagedByUpdate,
          'smoke test staged $name --help gagal — binary lama TIDAK '
              'disentuh: ${_tail(smoke?.stderr)}',
        );
      }
      staged[name] = tmp.path;
    }

    // 6b. Install atomik dengan backup + rollback lintas biner.
    final installed = <String>[];
    try {
      for (final name in built) {
        final dst = File('$installDir/$name');
        final backup = File('${backupDir.path}/$name');
        if (dst.existsSync()) {
          dst.copySync(backup.path);
        }
        installed.add(name);
        _replaceFile(staged[name]!, dst.path);
        final smoke = await _run(
          runner,
          dst.path,
          ['--help'],
          repoRoot,
          say,
          timeout: const Duration(seconds: 30),
        );
        if (smoke == null || smoke.exitCode != 0) {
          throw StateError(
            'smoke test terpasang $name --help gagal: ${_tail(smoke?.stderr)}',
          );
        }
        say('ter-install: ${dst.path}');
      }
    } catch (e) {
      // Rollback: kembalikan backup atau hapus binary baru yang gagal.
      for (final name in installed) {
        final dst = File('$installDir/$name');
        final backup = File('${backupDir.path}/$name');
        try {
          if (backup.existsSync()) {
            backup.copySync(dst.path);
          } else if (dst.existsSync()) {
            dst.deleteSync();
          }
        } catch (_) {} // best-effort: rollback tetap dicoba untuk biner lain
      }
      return _abort(
        log,
        branch,
        estop,
        estopEngagedByUpdate,
        'install gagal, rollback dilakukan: $e',
      );
    }
    for (final tmpPath in staged.values) {
      final tmp = File(tmpPath);
      if (tmp.existsSync()) {
        try {
          tmp.deleteSync();
        } catch (_) {} // best-effort: file staged sisa tidak menghalangi update
      }
    }
    say('backup binary sebelumnya disimpan di ${backupDir.path}');

    // 6c. Smoke daemon loopback (best-effort, never membatalkan update).
    final agentdPath = '$installDir/agentd';
    if (daemonSmoke &&
        built.contains('agentd') &&
        File(agentdPath).existsSync()) {
      await _smokeDaemonLoopback(agentdPath, say);
    }

    // 6d. Hint PATH bila install dir belum terdaftar di PATH.
    if (!_isInPath(installDir)) {
      say('hint: $installDir belum di PATH — tambahkan '
          'export PATH="$installDir:\$PATH" ke shell Anda agar `tiko`/'
          '`agentd` ter-resolve.');
    }

    // --- 6e. Web UI opsional (fail-soft) -------------------------------------
    // Update biner tidak pernah gagal karena Web UI: tanpa Flutter SDK user
    // diarahkan ke bundle release `tiko-web-ui.zip`.
    await _updateWebUi(repoRoot, runner, say);

    // --- 7. Restart daemon bila perlu ----------------------------------------
    var daemonRestarted = false;
    if (restart && isDaemonRunning != null && restartDaemon != null) {
      try {
        if (await isDaemonRunning()) {
          say('daemon sebelumnya berjalan — restart agar memakai biner baru...');
          daemonRestarted = await restartDaemon();
          if (!daemonRestarted) {
            say('restart daemon GAGAL — jalankan manual: tiko daemon restart');
          }
        } else {
          say('daemon tidak sedang berjalan — lewati restart.');
        }
      } catch (e) {
        say('restart daemon error (abaikan, update tetap sukses): $e');
      }
    }

    // --- 8. Release ESTOP ----------------------------------------------------
    if (estopEngagedByUpdate) {
      estop.release();
      estopStillEngaged = estop.isEngaged();
      say(estopStillEngaged ? 'ESTOP masih engaged (release gagal)!' : 'ESTOP released.');
    } else {
      estopStillEngaged = estop.isEngaged();
    }

    return SelfUpdateReport(
      ok: true,
      estopEngagedByUpdate: estopEngagedByUpdate,
      estopReleased: !estopStillEngaged,
      daemonRestarted: daemonRestarted,
      installed: installed,
      branch: branch,
      log: log,
    );
  } catch (e) {
    if (estopEngagedByUpdate) {
      estop.release();
      estopStillEngaged = estop.isEngaged();
    } else {
      estopStillEngaged = estop.isEngaged();
    }
    return SelfUpdateReport(
      ok: false,
      estopEngagedByUpdate: estopEngagedByUpdate,
      estopReleased: !estopStillEngaged,
      log: log,
      error: 'update gagal: $e',
    );
  } finally {
    await updateLock?.release();
  }
}

/// Build Web UI bila Flutter SDK tersedia. Fail-soft: kegagalan atau SDK
/// tidak terpasang tidak membatalkan update biner; user diarahkan ke bundle
/// release `tiko-web-ui.zip` sebagai alternatif tanpa Flutter.
Future<void> _updateWebUi(
  String repoRoot,
  UpdateProcRunner runner,
  void Function(String) say,
) async {
  try {
    final flutter = await _run(
      runner,
      'flutter',
      ['--version'],
      repoRoot,
      say,
      timeout: const Duration(seconds: 30),
    );
    if (flutter == null || flutter.exitCode != 0) {
      say('Flutter SDK tidak tersedia — lewati build Web UI. Untuk Web UI '
          'tanpa Flutter: unduh asset tiko-web-ui.zip dari GitHub release '
          'lalu setel WEB_ROOT ke hasil ekstraknya.');
      return;
    }
    final appDir = '$repoRoot/apps/agent_flutter';
    final pub = await _run(runner, 'flutter', ['pub', 'get'], appDir, say);
    if (pub == null || pub.exitCode != 0) {
      say('flutter pub get gagal — Web UI tidak di-build '
          '(update biner tetap sukses).');
      return;
    }
    final build = await _run(
      runner,
      'flutter',
      ['build', 'web', '--release'],
      appDir,
      say,
      timeout: _compileTimeout,
    );
    final webRoot = '$appDir/build/web';
    if (build == null ||
        build.exitCode != 0 ||
        !File('$webRoot/index.html').existsSync()) {
      say('flutter build web gagal — Web UI tidak di-build '
          '(update biner tetap sukses).');
      return;
    }
    say('Web UI ter-build di $webRoot — restart daemon agar aktif.');
  } catch (e) {
    say('build Web UI error (diabaikan, update tetap sukses): $e');
  }
}

SelfUpdateReport _abort(
  List<String> log,
  String branch,
  Estop estop,
  bool engagedByUpdate,
  String error,
) {
  if (engagedByUpdate) {
    estop.release();
    log.add('ESTOP released (abort).');
  }
  log.add('ABORT: $error');
  return SelfUpdateReport(
    ok: false,
    estopEngagedByUpdate: engagedByUpdate,
    estopReleased: !estop.isEngaged() || !engagedByUpdate,
    branch: branch,
    log: log,
    error: error,
  );
}

Future<UpdateProcOut?> _run(
  UpdateProcRunner runner,
  String executable,
  List<String> argv,
  String workingDirectory,
  void Function(String) say, {
  Duration? timeout,
}) async {
  say('\$ $executable ${argv.join(' ')}');
  try {
    return await runner(
      executable,
      argv,
      workingDirectory: workingDirectory,
      timeout: timeout,
    );
  } on ProcessException catch (e) {
    say('executable tidak tersedia: ${e.executable} (${e.message})');
    return null;
  } catch (e) {
    say('proses gagal: $e');
    return null;
  }
}

/// Pastikan file staged executable (bit +x) sebelum smoke/install. Windows
/// tidak memerlukan chmod; di POSIX kegagalan chmod adalah error nyata.
Future<void> _makeExecutable(
  UpdateProcRunner runner,
  String path,
  String workingDirectory,
  void Function(String) say,
) async {
  if (Platform.isWindows) return;
  final r = await _run(
    runner,
    'chmod',
    ['+x', path],
    workingDirectory,
    say,
    timeout: const Duration(seconds: 30),
  );
  if (r == null || r.exitCode != 0) {
    throw StateError('chmod +x gagal untuk $path');
  }
}

/// Rename atomik tmp → dst. Windows kadang menolak rename yang menimpa file
/// existing; fallback hapus dst lalu rename ulang. Backup dst sudah diambil
/// sebelum pemanggilan ini sehingga rollback tetap mungkin.
void _replaceFile(String tmpPath, String dstPath) {
  final tmp = File(tmpPath);
  final dst = File(dstPath);
  try {
    tmp.renameSync(dst.path);
  } on FileSystemException {
    if (!dst.existsSync()) rethrow;
    dst.deleteSync();
    tmp.renameSync(dst.path);
  }
}

/// True bila [dir] terdaftar di PATH environment proses.
bool _isInPath(String dir) {
  final normalized = dir.replaceAll('\\', '/');
  final path = Platform.environment['PATH'] ?? '';
  return path
      .split(Platform.pathSeparator)
      .any((p) => p.replaceAll('\\', '/') == normalized);
}

/// Smoke daemon loopback best-effort: start agentd terpasang dengan config
/// temporer (provider mock, port bebas) dan poll `/health`. Gagal/tidak
/// merespons TIDAK pernah membatalkan update — hanya dicatat di log.
Future<void> _smokeDaemonLoopback(
  String agentdPath,
  void Function(String) say,
) async {
  Directory? temp;
  Process? proc;
  try {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    temp = await Directory.systemTemp.createTemp('tiko-update-smoke-');
    final tempPath = temp.path.replaceAll('\\', '/');
    final configDir = Directory('${temp.path}/config')..createSync();
    final configFile = File('${configDir.path}/agent.yaml');
    await configFile.writeAsString('''
profile: default
workspace: "$tempPath/workspace"
storage:
  data_dir: "$tempPath/data"
api:
  port: $port
providers:
  default_chat: mock
  chat:
    mock:
      type: mock
''');
    proc = await Process.start(
      agentdPath,
      [],
      workingDirectory: temp.path,
      environment: {
        ...Platform.environment,
        'TIKO_CONFIG': configFile.path,
        'API_PORT': '$port',
      },
    );
    unawaited(proc.stdout.drain<void>());
    unawaited(proc.stderr.drain<void>());
    final client = HttpClient();
    final deadline = DateTime.now().add(const Duration(seconds: 25));
    var healthy = false;
    while (DateTime.now().isBefore(deadline)) {
      try {
        final req = await client.getUrl(
          Uri.parse('http://127.0.0.1:$port/health'),
        );
        final res = await req.close().timeout(const Duration(seconds: 3));
        if (res.statusCode == 200) {
          healthy = true;
          break;
        }
      } catch (_) {} // best-effort: daemon belum siap, coba lagi
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    client.close(force: true);
    if (healthy) {
      say('smoke daemon loopback OK (port $port).');
    } else {
      say('smoke daemon loopback tidak merespons dalam 25 detik — update '
          'biner tetap sukses; periksa config dengan `tiko doctor`.');
    }
  } catch (e) {
    say('smoke daemon loopback error (diabaikan, update tetap sukses): $e');
  } finally {
    proc?.kill();
    final dir = temp;
    if (dir != null && dir.existsSync()) {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {} // best-effort: temp dir sisa tidak menghalangi update
    }
  }
}

String _tail(String? s) {
  if (s == null) return 'tidak ada output';
  final t = s.trim();
  if (t.isEmpty) return 'tidak ada output';
  return t.length <= 400 ? t : '…${t.substring(t.length - 400)}';
}
