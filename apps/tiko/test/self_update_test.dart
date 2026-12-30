import 'dart:io';

import 'package:tiko/self_update.dart';
import 'package:test/test.dart';

UpdateProcOut _out(int code, [String stdout = '', String stderr = '']) =>
    UpdateProcOut(exitCode: code, stdout: stdout, stderr: stderr);

/// Runner mock: memetakan argv pertama → script kecil, semua state in-memory.
class FakeRunner {
  FakeRunner(this._script);

  final UpdateProcOut Function(String exe, List<String> argv) _script;
  final List<(String, List<String>)> calls = [];

  UpdateProcRunner get fn => (exe, argv, {workingDirectory, timeout}) async {
        calls.add((exe, argv));
        return _script(exe, argv);
      };

  bool called(String exe, List<String> contains) => calls.any((c) =>
      c.$1 == exe &&
      contains.every((frag) => c.$2.any((a) => a.contains(frag))));
}

void main() {
  group('parseUpdateArgs', () {
    test('default', () {
      final a = parseUpdateArgs([]);
      expect(a, isNotNull);
      expect(a!.prefix, isNull);
      expect(a.restart, isTrue);
      expect(a.dryRun, isFalse);
    });

    test('semua opsi terbaca', () {
      final a = parseUpdateArgs(['--prefix', '/opt/tiko', '--no-restart', '--dry-run']);
      expect(a!.prefix, '/opt/tiko');
      expect(a.restart, isFalse);
      expect(a.dryRun, isTrue);
    });

    test('opsi tak dikenal → null + onUnknown', () {
      final msgs = <String>[];
      expect(parseUpdateArgs(['--ngawur'], onUnknown: msgs.add), isNull);
      expect(msgs.single, contains('--ngawur'));
    });
  });

  group('buildUpdateStepLabels', () {
    test('urutan: build semua sebelum install', () {
      final labels = buildUpdateStepLabels();
      final buildIdx = labels.indexWhere((l) => l.startsWith('dart compile'));
      final installIdx = labels.indexWhere((l) => l.contains('install atomik'));
      final smokeIdx = labels.indexWhere((l) => l.contains('terpasang'));
      expect(buildIdx, greaterThan(-1));
      expect(installIdx, greaterThan(buildIdx));
      expect(smokeIdx, greaterThan(installIdx));
    });
  });

  group('runSelfUpdate', () {
    late Directory tmp;

    setUp(() => tmp = Directory.systemTemp.createTempSync('tiko-update-test'));
    tearDown(() => tmp.deleteSync(recursive: true));

    FakeRunner upToDateRunner() => FakeRunner((exe, argv) {
          if (exe == 'git' && argv.contains('--is-inside-work-tree')) {
            return _out(0, 'true\n');
          }
          if (exe == 'git' && argv.contains('--abbrev-ref')) {
            return _out(0, 'main\n');
          }
          if (exe == 'git' && argv.contains('--porcelain')) return _out(0, '');
          if (exe == 'git' && argv.contains('fetch')) return _out(0);
          if (exe == 'git' && argv.contains('HEAD')) return _out(0, 'abc123\n');
          if (exe == 'git' && argv.contains('origin/main')) return _out(0, 'abc123\n');
          return _out(0);
        });

    test('bukan repo git → ditolak fail-closed', () async {
      final r = await runSelfUpdate(
        repoRoot: tmp.path,
        dataDir: '${tmp.path}/data',
        runner: FakeRunner((_, __) => _out(1, '', 'not a git repo')).fn,
      );
      expect(r.ok, isFalse);
      expect(r.error, contains('bukan repo git'));
    });

    test('working tree kotor + sudah up-to-date → ok, tanpa merge', () async {
      final dataDir = Directory('${tmp.path}/data')..createSync();
      final runner = FakeRunner((exe, argv) {
        if (exe == 'git' && argv.contains('--is-inside-work-tree')) {
          return _out(0, 'true\n');
        }
        if (exe == 'git' && argv.contains('--abbrev-ref')) {
          return _out(0, 'main\n');
        }
        if (exe == 'git' && argv.contains('--porcelain')) {
          return _out(0, ' M apps/tiko/bin/tiko.dart\n');
        }
        if (exe == 'git' && argv.contains('fetch')) return _out(0);
        if (exe == 'git' && argv.contains('HEAD')) return _out(0, 'abc123\n');
        if (exe == 'git' && argv.contains('origin/main')) {
          return _out(0, 'abc123\n');
        }
        return _out(0);
      });
      final r = await runSelfUpdate(
        repoRoot: tmp.path,
        dataDir: dataDir.path,
        runner: runner.fn,
      );
      expect(r.ok, isTrue);
      expect(r.upToDate, isTrue);
      expect(runner.called('git', ['merge']), isFalse);
      expect(r.estopEngagedByUpdate, isFalse);
    });

    test('working tree kotor + ada update → merge memakai --autostash',
        () async {
      final dataDir = '${tmp.path}/data';
      final runner = FakeRunner((exe, argv) {
        if (exe == 'git' && argv.contains('--is-inside-work-tree')) {
          return _out(0, 'true\n');
        }
        if (exe == 'git' && argv.contains('--abbrev-ref')) return _out(0, 'main\n');
        if (exe == 'git' && argv.contains('--porcelain')) {
          return _out(0, ' M apps/tiko/bin/tiko.dart\n');
        }
        if (exe == 'git' && argv.contains('fetch')) return _out(0);
        if (exe == 'git' && argv.contains('HEAD')) return _out(0, 'aaa\n');
        if (exe == 'git' && argv.contains('origin/main')) return _out(0, 'bbb\n');
        if (exe == 'git' && argv.contains('--ff-only')) return _out(0);
        if (exe == 'dart' && argv.contains('pub')) return _out(0);
        if (exe == 'dart' && argv.contains('compile')) {
          return _out(1, '', 'Error: compilation failed');
        }
        return _out(0);
      });
      final r = await runSelfUpdate(
        repoRoot: tmp.path,
        dataDir: dataDir,
        runner: runner.fn,
        isDaemonRunning: () async => false,
      );
      // Tree kotor tidak lagi menolak update; alur lanjut sampai compile.
      expect(runner.called('git', ['merge', '--autostash']), isTrue);
      expect(r.error, contains('compile'));
      expect(File('$dataDir/ESTOP').existsSync(), isFalse);
    });

    test('smoke terpasang gagal → rollback memulihkan binary lama', () async {
      final dataDir = '${tmp.path}/data';
      final prefix = '${tmp.path}/bin';
      Directory(prefix).createSync();
      File('$prefix/tiko').writeAsStringSync('LAMA-TIKO');
      File('$prefix/agentd').writeAsStringSync('LAMA-AGENTD');
      var buildCounter = 0;
      final runner = FakeRunner((exe, argv) {
        if (exe == 'git' && argv.contains('--is-inside-work-tree')) {
          return _out(0, 'true\n');
        }
        if (exe == 'git' && argv.contains('--abbrev-ref')) {
          return _out(0, 'main\n');
        }
        if (exe == 'git' && argv.contains('--porcelain')) return _out(0, '');
        if (exe == 'git' && argv.contains('fetch')) return _out(0);
        if (exe == 'git' && argv.contains('HEAD')) return _out(0, 'aaa\n');
        if (exe == 'git' && argv.contains('origin/main')) return _out(0, 'bbb\n');
        if (exe == 'git' && argv.contains('--ff-only')) return _out(0);
        if (exe == 'dart' && argv.contains('pub')) return _out(0);
        if (exe == 'dart' && argv.contains('compile')) {
          final oi = argv.indexOf('-o');
          File(argv[oi + 1]).parent.createSync(recursive: true);
          File(argv[oi + 1]).writeAsStringSync('BARU-$buildCounter');
          buildCounter++;
          return _out(0);
        }
        // Hanya smoke TERPASANG agentd yang gagal; staged & tiko tetap ok.
        if (exe == '$prefix/agentd' && argv.contains('--help')) {
          return _out(1, '', 'smoke boom');
        }
        return _out(0);
      });
      final r = await runSelfUpdate(
        repoRoot: tmp.path,
        dataDir: dataDir,
        runner: runner.fn,
        prefix: prefix,
        isDaemonRunning: () async => false,
      );
      expect(r.ok, isFalse);
      expect(r.error, contains('rollback'));
      expect(File('$prefix/tiko').readAsStringSync(), 'LAMA-TIKO');
      expect(File('$prefix/agentd').readAsStringSync(), 'LAMA-AGENTD');
      expect(File('$dataDir/ESTOP').existsSync(), isFalse);
    });

    test('lock update sudah dipegang → ditolak tanpa fetch', () async {
      final dataDir = Directory('${tmp.path}/data')..createSync();
      File('${dataDir.path}/tiko-update.lock').writeAsStringSync('held');
      final runner = upToDateRunner();
      final r = await runSelfUpdate(
        repoRoot: tmp.path,
        dataDir: dataDir.path,
        runner: runner.fn,
        lockTimeout: const Duration(milliseconds: 200),
      );
      expect(r.ok, isFalse);
      expect(r.error, contains('update lain sedang berjalan'));
      expect(runner.called('git', ['fetch']), isFalse);
    });

    test('HEAD == origin → up-to-date, tanpa ESTOP dan tanpa compile', () async {
      final runner = upToDateRunner();
      final r = await runSelfUpdate(
        repoRoot: tmp.path,
        dataDir: '${tmp.path}/data',
        runner: runner.fn,
      );
      expect(r.ok, isTrue);
      expect(r.upToDate, isTrue);
      expect(r.estopEngagedByUpdate, isFalse);
      expect(runner.called('dart', ['pub']), isFalse);
    });

    test('dry-run hanya mencetak rencana (tanpa fetch/ESTOP/pub get)', () async {
      final runner = upToDateRunner();
      final r = await runSelfUpdate(
        repoRoot: tmp.path,
        dataDir: '${tmp.path}/data',
        runner: runner.fn,
        dryRun: true,
      );
      expect(r.ok, isTrue);
      expect(r.dryRun, isTrue);
      expect(runner.called('git', ['fetch']), isFalse);
      expect(runner.called('dart', ['pub']), isFalse);
      expect(
        File('${tmp.path}/data/ESTOP').existsSync(),
        isFalse,
      );
    });

    test('remote branch hilang → abort jujur, ESTOP tidak pernah engage',
        () async {
      final runner = FakeRunner((exe, argv) {
        if (exe == 'git' && argv.contains('--is-inside-work-tree')) {
          return _out(0, 'true\n');
        }
        if (exe == 'git' && argv.contains('--abbrev-ref')) return _out(0, 'main\n');
        if (exe == 'git' && argv.contains('--porcelain')) return _out(0, '');
        if (exe == 'git' && argv.contains('fetch')) return _out(0);
        if (exe == 'git' && argv.contains('HEAD')) return _out(0, 'abc123\n');
        if (exe == 'git' && argv.contains('origin/main')) {
          return _out(128, '', "fatal: ambiguous argument 'origin/main'");
        }
        return _out(0);
      });
      final r = await runSelfUpdate(
        repoRoot: tmp.path,
        dataDir: '${tmp.path}/data',
        runner: runner.fn,
      );
      expect(r.ok, isFalse);
      expect(r.error, contains('tidak ada di origin'));
      expect(File('${tmp.path}/data/ESTOP').existsSync(), isFalse);
    });

    test('compile gagal → abort, biner terpasang tidak disentuh, ESTOP released',
        () async {
      final dataDir = '${tmp.path}/data';
      final prefix = '${tmp.path}/bin';
      Directory(prefix).createSync();
      File('$prefix/tiko').writeAsStringSync('LAMA');
      final runner = FakeRunner((exe, argv) {
        if (exe == 'git' && argv.contains('--is-inside-work-tree')) {
          return _out(0, 'true\n');
        }
        if (exe == 'git' && argv.contains('--abbrev-ref')) return _out(0, 'main\n');
        if (exe == 'git' && argv.contains('--porcelain')) return _out(0, '');
        if (exe == 'git' && argv.contains('fetch')) return _out(0);
        if (exe == 'git' && argv.contains('HEAD')) return _out(0, 'aaa\n');
        if (exe == 'git' && argv.contains('origin/main')) return _out(0, 'bbb\n');
        if (exe == 'git' && argv.contains('--ff-only')) return _out(0);
        if (exe == 'dart' && argv.contains('pub')) return _out(0);
        if (exe == 'dart' && argv.contains('compile')) {
          return _out(1, '', 'Error: compilation failed');
        }
        return _out(0);
      });
      final r = await runSelfUpdate(
        repoRoot: tmp.path,
        dataDir: dataDir,
        runner: runner.fn,
        prefix: prefix,
        isDaemonRunning: () async => false,
      );
      expect(r.ok, isFalse);
      expect(r.error, contains('compile'));
      expect(File('$prefix/tiko').readAsStringSync(), 'LAMA');
      expect(File('$dataDir/ESTOP').existsSync(), isFalse);
    });

    test('sukses end-to-end: install atomik + smoke + ESTOP released', () async {
      final dataDir = '${tmp.path}/data';
      final prefix = '${tmp.path}/bin';
      Directory(prefix).createSync();
      var buildCounter = 0;
      final runner = FakeRunner((exe, argv) {
        if (exe == 'git' && argv.contains('--is-inside-work-tree')) {
          return _out(0, 'true\n');
        }
        if (exe == 'git' && argv.contains('--abbrev-ref')) return _out(0, 'main\n');
        if (exe == 'git' && argv.contains('--porcelain')) return _out(0, '');
        if (exe == 'git' && argv.contains('fetch')) return _out(0);
        if (exe == 'git' && argv.contains('HEAD')) return _out(0, 'aaa\n');
        if (exe == 'git' && argv.contains('origin/main')) return _out(0, 'bbb\n');
        if (exe == 'git' && argv.contains('--ff-only')) return _out(0);
        if (exe == 'dart' && argv.contains('pub')) return _out(0);
        if (exe == 'dart' && argv.contains('compile')) {
          final oi = argv.indexOf('-o');
          File(argv[oi + 1]).parent.createSync(recursive: true);
          File(argv[oi + 1]).writeAsStringSync('BINER-$buildCounter');
          buildCounter++;
          return _out(0);
        }
        return _out(0);
      });
      final r = await runSelfUpdate(
        repoRoot: tmp.path,
        dataDir: dataDir,
        runner: runner.fn,
        prefix: prefix,
        restart: true,
        isDaemonRunning: () async => true,
        restartDaemon: () async => true,
      );
      expect(r.ok, isTrue);
      expect(r.estopEngagedByUpdate, isTrue);
      expect(r.estopReleased, isTrue);
      expect(r.daemonRestarted, isTrue);
      expect(r.installed.length, 2);
      for (final name in ['tiko', 'agentd']) {
        expect(File('$prefix/$name').readAsStringSync(), startsWith('BINER-'));
      }
      expect(
        Directory(prefix)
            .listSync()
            .whereType<File>()
            .where((f) => f.path.contains('.tiko-update'))
            .length,
        0,
      );
      expect(File('$dataDir/ESTOP').existsSync(), isFalse);
      expect(runner.called('git', ['merge', '--ff-only']), isTrue);
    });

    test('sukses tanpa Flutter SDK: Web UI di-skip dengan hint, update tetap ok',
        () async {
      final dataDir = '${tmp.path}/data';
      final prefix = '${tmp.path}/bin';
      Directory(prefix).createSync();
      final runner = FakeRunner((exe, argv) {
        if (exe == 'git' && argv.contains('--is-inside-work-tree')) {
          return _out(0, 'true\n');
        }
        if (exe == 'git' && argv.contains('--abbrev-ref')) return _out(0, 'main\n');
        if (exe == 'git' && argv.contains('--porcelain')) return _out(0, '');
        if (exe == 'git' && argv.contains('fetch')) return _out(0);
        if (exe == 'git' && argv.contains('HEAD')) return _out(0, 'aaa\n');
        if (exe == 'git' && argv.contains('origin/main')) return _out(0, 'bbb\n');
        if (exe == 'git' && argv.contains('--ff-only')) return _out(0);
        if (exe == 'dart' && argv.contains('pub')) return _out(0);
        if (exe == 'dart' && argv.contains('compile')) {
          final oi = argv.indexOf('-o');
          File(argv[oi + 1]).parent.createSync(recursive: true);
          File(argv[oi + 1]).writeAsStringSync('BINER');
          return _out(0);
        }
        if (exe == 'flutter') return _out(127, '', 'not found');
        return _out(0);
      });
      final r = await runSelfUpdate(
        repoRoot: tmp.path,
        dataDir: dataDir,
        runner: runner.fn,
        prefix: prefix,
        restart: false,
      );
      expect(r.ok, isTrue);
      expect(r.installed.length, 2);
      expect(
        r.log.any((l) => l.contains('Flutter SDK tidak tersedia')),
        isTrue,
      );
      expect(runner.called('flutter', ['build']), isFalse);
    });

    test('ESTOP sudah engaged sebelumnya: tidak dilepas update', () async {
      final dataDir = '${tmp.path}/data';
      Directory(dataDir).createSync();
      File('$dataDir/ESTOP').writeAsStringSync('{"reason":"user"}\n');
      final prefix = '${tmp.path}/bin';
      Directory(prefix).createSync();
      final runner = FakeRunner((exe, argv) {
        if (exe == 'git' && argv.contains('--is-inside-work-tree')) {
          return _out(0, 'true\n');
        }
        if (exe == 'git' && argv.contains('--abbrev-ref')) return _out(0, 'main\n');
        if (exe == 'git' && argv.contains('--porcelain')) return _out(0, '');
        if (exe == 'git' && argv.contains('fetch')) return _out(0);
        if (exe == 'git' && argv.contains('HEAD')) return _out(0, 'aaa\n');
        if (exe == 'git' && argv.contains('origin/main')) return _out(0, 'bbb\n');
        if (exe == 'dart' && argv.contains('pub')) return _out(0);
        if (exe == 'dart' && argv.contains('compile')) {
          final oi = argv.indexOf('-o');
          File(argv[oi + 1]).parent.createSync(recursive: true);
          File(argv[oi + 1]).writeAsStringSync('BINER');
          return _out(0);
        }
        return _out(0);
      });
      final r = await runSelfUpdate(
        repoRoot: tmp.path,
        dataDir: dataDir,
        runner: runner.fn,
        prefix: prefix,
        restart: false,
      );
      expect(r.ok, isTrue);
      expect(r.estopEngagedByUpdate, isFalse);
      expect(r.estopReleased, isFalse);
      expect(File('$dataDir/ESTOP').existsSync(), isTrue);
    });

    test('dart tidak tersedia (ProcessException) → error jujur', () async {
      final runner = FakeRunner((exe, argv) {
        if (exe == 'git' && argv.contains('--is-inside-work-tree')) {
          return _out(0, 'true\n');
        }
        if (exe == 'git' && argv.contains('--abbrev-ref')) return _out(0, 'main\n');
        if (exe == 'git' && argv.contains('--porcelain')) return _out(0, '');
        if (exe == 'git' && argv.contains('fetch')) return _out(0);
        if (exe == 'git' && argv.contains('HEAD')) return _out(0, 'aaa\n');
        if (exe == 'git' && argv.contains('origin/main')) return _out(0, 'bbb\n');
        throw const ProcessException('dart', ['pub'], 'No such file');
      });
      final r = await runSelfUpdate(
        repoRoot: tmp.path,
        dataDir: '${tmp.path}/data',
        runner: runner.fn,
      );
      expect(r.ok, isFalse);
      expect(r.error, contains('gagal'));
    });
  });
}
