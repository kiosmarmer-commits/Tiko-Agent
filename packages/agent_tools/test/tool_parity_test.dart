import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:archive/archive.dart';
import 'package:test/test.dart';

/// Tool baru paritas debugging/file-management: git_blame, log_probe
/// (filter level+since), verify_project (ringkasan terstruktur),
/// process_bg (list/ps/kill_pid), file_ops (file_info/move_copy/diff_files/
/// delete_file/data_parse/file_watcher), unzip_archive (tar.gz).
void main() {
  late Directory tmp;
  late Session session;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('tiko_toolparity_');
    session = Session(id: 's', channel: 'cli', userKey: 'u');
  });

  tearDown(() {
    tmp.deleteSync(recursive: true);
  });

  ToolContext ctx() => ToolContext(session: session, workspacePath: tmp.path);

  group('git_blame', () {
    test('menampilkan penulis per baris', () async {
      final git = Process.runSync('git', ['--version'], runInShell: false);
      if (git.exitCode != 0) return; // host tanpa git — lewati (jujur).
      Future<void> run(List<String> argv) async {
        final r = await Process.run('git', ['-C', tmp.path, ...argv],
            runInShell: false);
        expect(r.exitCode, 0, reason: r.stderr as String);
      }

      await run(['init', '-q']);
      await run(['config', 'user.email', 't@example.test']);
      await run(['config', 'user.name', 'Tiko']);
      await run(['config', 'commit.gpgsign', 'false']);
      File('${tmp.path}/k.txt').writeAsStringSync('baris satu\nbaris dua\n');
      await run(['add', 'k.txt']);
      await run(['commit', '-q', '-m', 'init k']);

      final tool = GitBlameTool(runner: GitCommandRunner(workspaceRoot: tmp.path));
      final res = await tool.run({'path': 'k.txt'}, ctx());
      expect(res.isError, isFalse);
      expect(res.content, contains('Tiko'));
      expect(res.content, contains('baris dua'));
    });

    test('path di luar workspace ditolak', () async {
      final tool = GitBlameTool(runner: GitCommandRunner(workspaceRoot: tmp.path));
      final res = await tool.run({'path': '../../etc/passwd'}, ctx());
      expect(res.isError, isTrue);
    });
  });

  group('log_probe filter', () {
    late Directory logs;
    setUp(() {
      logs = Directory('${tmp.path}/logs')..createSync();
      final now = DateTime.now().toUtc();
      String at(int daysAgo) =>
          now.subtract(Duration(days: daysAgo)).toIso8601String();
      File('${logs.path}/app.log').writeAsStringSync(
        '${at(1)} INFO mulai\n'
        '${at(1)} ERROR gagal koneksi\n'
        '${at(1)} WARN lambat\n'
        '${at(1)} DEBUG detail\n'
        '  continuation tanpa timestamp\n'
        '${at(60)} ERROR lama sekali\n',
      );
    });

    test('level=error hanya baris error', () async {
      final tool = LogProbeTool(logsDir: logs.path);
      final res = await tool.run({'sub': 'tail', 'level': 'error'}, ctx());
      expect(res.isError, isFalse);
      expect(res.content, contains('gagal koneksi'));
      expect(res.content, contains('lama sekali'));
      expect(res.content, isNot(contains('lambat')));
      expect(res.content, isNot(contains('DEBUG detail')));
    });

    test('since durasi membuang entry lama', () async {
      final tool = LogProbeTool(logsDir: logs.path);
      final res = await tool.run({'sub': 'tail', 'since': '30d'}, ctx());
      expect(res.content, isNot(contains('lama sekali')));
      expect(res.content, contains('gagal koneksi'));
    });

    test('since invalid fail-closed', () async {
      final tool = LogProbeTool(logsDir: logs.path);
      final res = await tool.run({'sub': 'tail', 'since': 'bukan-waktu'}, ctx());
      expect(res.isError, isTrue);
    });

    test('grep dengan level', () async {
      final tool = LogProbeTool(logsDir: logs.path);
      final res = await tool.run(
          {'sub': 'grep', 'query': 'koneksi', 'level': 'error'}, ctx());
      expect(res.content, contains('gagal koneksi'));
    });
  });

  group('parseTestSummary', () {
    test('dart test semua lolos', () {
      final s = parseTestSummary('00:10 +42: All tests passed!');
      expect(s['passed'], 42);
      expect(s['failed'], 0);
    });

    test('dart test ada gagal', () {
      final out = '00:10 +40 -2: suatu test [E]\n'
          '00:11 +40 -2: Some tests failed.';
      final s = parseTestSummary(out);
      expect(s['passed'], 40);
      expect(s['failed'], 2);
      final failures = s['failures'] as List;
      expect(failures.first['name'], contains('suatu test'));
    });

    test('pytest', () {
      final s = parseTestSummary('3 failed, 20 passed, 1 skipped in 0.5s\n'
          'FAILED test_x.py::test_a\n');
      expect(s['passed'], 20);
      expect(s['failed'], 3);
      expect(s['skipped'], 1);
    });

    test('cargo test', () {
      final s = parseTestSummary('test result: ok. 10 passed; 0 failed; 2 ignored');
      expect(s['passed'], 10);
      expect(s['skipped'], 2);
    });

    test('dart analyzer bersih', () {
      final s = parseTestSummary('Analyzing x...\nNo issues found!');
      expect(s['analysis_clean'], isTrue);
    });

    test('output tidak dikenali → kosong (null-tolerant)', () {
      expect(parseTestSummary('halo dunia acak'), isEmpty);
    });
  });

  group('process_bg list/kill_pid', () {
    test('list proses terdaftar', () async {
      final reg = ProcessRegistry(
        checkpointPath: '${tmp.path}/proc.json',
        defaultWorkingDirectory: tmp.path,
      );
      final tool = BackgroundProcessTool(registry: reg);
      final res = await tool.run({'action': 'list'}, ctx());
      expect(res.content, contains('tidak ada proses background'));
    });

    test('kill_pid menolak pid <= 1 dan invalid', () async {
      final reg = ProcessRegistry(
        checkpointPath: '${tmp.path}/proc.json',
        defaultWorkingDirectory: tmp.path,
      );
      final tool = BackgroundProcessTool(registry: reg);
      final res = await tool.run({'action': 'kill_pid', 'pid': 1}, ctx());
      expect(res.isError, isTrue);
      final res2 = await tool.run({'action': 'kill_pid'}, ctx());
      expect(res2.isError, isTrue);
    });

    test('kill_pid pid mati dilaporkan jujur', () async {
      final reg = ProcessRegistry(
        checkpointPath: '${tmp.path}/proc.json',
        defaultWorkingDirectory: tmp.path,
      );
      final tool = BackgroundProcessTool(registry: reg);
      final res = await tool.run({'action': 'kill_pid', 'pid': 999999}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('tidak hidup'));
    });
  });

  group('file_ops', () {
    test('file_info menampilkan ukuran + baris + sha256', () async {
      File('${tmp.path}/a.txt').writeAsStringSync('satu\ndua\n');
      final tool = FileInfoTool(workspaceRoot: tmp.path);
      final res = await tool.run({'path': 'a.txt'}, ctx());
      expect(res.content, contains('lines: 2'));
      expect(res.content, contains('sha256:'));
    });

    test('move_copy: pindah + tolak tujuan ada', () async {
      File('${tmp.path}/a.txt').writeAsStringSync('isi\n');
      final tool = MoveCopyTool(workspaceRoot: tmp.path);
      final ok = await tool.run({'src': 'a.txt', 'dest': 'b.txt'}, ctx());
      expect(ok.content, contains('moved'));
      expect(File('${tmp.path}/a.txt').existsSync(), isFalse);
      final gagal = await tool.run({'src': 'b.txt', 'dest': 'b.txt'}, ctx());
      expect(gagal.isError, isTrue);
    });

    test('diff_files menghasilkan unified diff', () async {
      File('${tmp.path}/a.txt').writeAsStringSync('satu\ndua\ntiga\n');
      File('${tmp.path}/b.txt').writeAsStringSync('satu\nDUA\ntiga\n');
      final tool = DiffFilesTool(workspaceRoot: tmp.path);
      final res = await tool.run({'a': 'a.txt', 'b': 'b.txt'}, ctx());
      expect(res.content, contains('--- a/a.txt'));
      expect(res.content, contains('-dua'));
      expect(res.content, contains('+DUA'));
    });

    test('delete_file memindah ke trash, bukan menghapus', () async {
      File('${tmp.path}/hapus.txt').writeAsStringSync('x\n');
      final tool = DeleteFileTool(workspaceRoot: tmp.path);
      final res = await tool.run({'path': 'hapus.txt'}, ctx());
      expect(res.isError, isFalse);
      expect(res.content, contains('data/trash'));
      expect(File('${tmp.path}/hapus.txt').existsSync(), isFalse);
      expect(Directory('${tmp.path}/data/trash').listSync().length, 1);
    });

    test('data_parse JSON dan CSV', () async {
      final tool = DataParseTool(workspaceRoot: tmp.path);
      final j = await tool.run({'text': '{"a": 1}'}, ctx());
      expect(j.content, contains('"format":"json"'));
      final c = await tool.run({'text': 'x,y\n1,2\n3,4\n'}, ctx());
      expect(c.content, contains('"row_count":2'));
      expect(c.content, contains('"x":"1"'));
    });

    test('file_watcher start + status', () async {
      final tool = FileWatchTool(workspaceRoot: tmp.path);
      final start = await tool.run({'action': 'start', 'path': '.'}, ctx());
      expect(start.content, contains('watcher aktif'));
      File('${tmp.path}/ev.txt').writeAsStringSync('x\n');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final status = await tool.run({'action': 'status'}, ctx());
      expect(status.content, contains('watch-1'));
      final stop = await tool.run({'action': 'stop', 'id': 'watch-1'}, ctx());
      expect(stop.content, contains('dihentikan'));
    });
  });

  group('unzip_archive tar.gz', () {
    test('ekstrak tar.gz di dalam workspace', () async {
      // Bangun tar.gz valid via zip? Tidak — buat tar.gz minimal dengan
      // bytes tar yang sudah di-gzip oleh decoder uji: gunakan archive pkg.
      // Lebih jujur: buat tar.gz via dart di test ini.
      // ignore: avoid_dynamic_calls
      final tarBytes = _makeTarGz({'c/x.txt': 'halo'});
      File('${tmp.path}/arsip.tar.gz').writeAsBytesSync(tarBytes);
      final tool = UnzipArchiveTool(workspaceRoot: tmp.path);
      final res = await tool.run({'path': 'arsip.tar.gz'}, ctx());
      expect(res.isError, isFalse);
      expect(File('${tmp.path}/arsip/c/x.txt').existsSync(), isTrue);
      expect(File('${tmp.path}/arsip/c/x.txt').readAsStringSync(), 'halo');
    });
  });
}

/// Bangun tar.gz kecil untuk test (tar header USTAR minimal + gzip via
/// `archive` GZipEncoder yang dipakai tool juga).
List<int> _makeTarGz(Map<String, String> files) {
  // Tar 512-byte header + konten; cukup untuk TarDecoder.
  final tarBytes = <int>[];
  files.forEach((name, content) {
    final data = content.codeUnits;
    final header = List<int>.filled(512, 0);
    void put(int offset, String s) {
      for (var i = 0; i < s.length; i++) {
        header[offset + i] = s.codeUnitAt(i);
      }
    }

    put(0, name);
    put(100, '0000644 ');
    put(108, '0000000 ');
    put(116, '0000000 ');
    put(124, '${data.length.toRadixString(8).padLeft(11, '0')} ');
    put(136, '00000000000 ');
    header[156] = 0x30; // '0' regular file
    put(257, 'ustar ');
    put(265, '00');
    var chksum = 0;
    for (var i = 0; i < 512; i++) {
      chksum += (i >= 148 && i < 156) ? 32 : header[i];
    }
    put(148, '${chksum.toRadixString(8).padLeft(6, '0')} ');
    tarBytes
      ..addAll(header)
      ..addAll(data);
    final pad = (512 - (data.length % 512)) % 512;
    tarBytes.addAll(List<int>.filled(pad, 0));
  });
  tarBytes.addAll(List<int>.filled(1024, 0));
  return GZipEncoder().encode(tarBytes);
}
