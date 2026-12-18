import 'dart:async';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// Test archive_external dengan probe + runner di-inject — tanpa biner
/// host dan tanpa jaringan.
void main() {
  late Directory tmp;

  ToolContext ctx() => ToolContext(
    session: Session(id: 's', channel: 'cli', userKey: 'u'),
    workspacePath: tmp.path,
  );

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('tiko-archext-test');
    File('${tmp.path}/arsip.7z').writeAsBytesSync([1, 2, 3]);
    File('${tmp.path}/data.txt').writeAsStringSync('isi\n');
    Directory('${tmp.path}/folder').createSync();
  });

  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  ArchiveExternalTool tool({
    ArchiveProcessRunner? runner,
    ArchiveBinaryProbe? probe,
  }) => ArchiveExternalTool(runner: runner, probe: probe);

  group('validasi argumen', () {
    test('operation tidak dikenal ditolak', () async {
      final r = await tool(
        probe: (_) async => true,
      ).run({'operation': 'delete', 'format': '7z', 'path': 'arsip.7z'}, ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('list, extract, atau create'));
    });

    test('format tidak dikenal ditolak', () async {
      final r = await tool(
        probe: (_) async => true,
      ).run({'operation': 'list', 'format': 'zip', 'path': 'arsip.7z'}, ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('7z, rar, zst'));
    });

    test('path kosong ditolak', () async {
      final r = await tool(
        probe: (_) async => true,
      ).run({'operation': 'list', 'format': '7z', 'path': ''}, ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('path wajib'));
    });

    test('path di luar workspace ditolak', () async {
      final r = await tool(
        probe: (_) async => true,
      ).run({'operation': 'list', 'format': '7z', 'path': '../evil.7z'}, ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('di luar workspace'));
    });

    test('path tidak ada ditolak', () async {
      final r = await tool(
        probe: (_) async => true,
      ).run({'operation': 'list', 'format': '7z', 'path': 'hantu.7z'}, ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('tidak ditemukan'));
    });

    test('dest wajib untuk extract', () async {
      final r = await tool(probe: (_) async => true).run({
        'operation': 'extract',
        'format': '7z',
        'path': 'arsip.7z',
      }, ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('dest wajib'));
    });
  });

  group('batasan .zst', () {
    test('operation list ditolak untuk zst', () async {
      final r = await tool(
        probe: (_) async => true,
      ).run({'operation': 'list', 'format': 'zst', 'path': 'data.txt'}, ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('zst hanya mendukung'));
    });

    test('create zst pada folder ditolak (single-file)', () async {
      final r = await tool(
        probe: (_) async => true,
      ).run({'operation': 'create', 'format': 'zst', 'path': 'folder'}, ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('single-file'));
    });
  });

  group('fail-closed tanpa biner', () {
    test('tidak ada biner → pesan jujur + kandidat', () async {
      final probed = <String>[];
      final r = await tool(
        probe: (b) async {
          probed.add(b);
          return false;
        },
      ).run({'operation': 'list', 'format': '7z', 'path': 'arsip.7z'}, ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('fail-closed'));
      expect(probed, ['7z', '7zz', '7za']);
      expect(r.content, contains('zip_archive'));
    });

    test('rar: probe berhenti di kandidat pertama yang cocok', () async {
      final probed = <String>[];
      final r = await tool(
        probe: (b) async {
          probed.add(b);
          return b == 'unrar';
        },
        runner: (_, __) async => ProcessResult(0, 0, '', ''),
      ).run({'operation': 'list', 'format': 'rar', 'path': 'arsip.7z'}, ctx());
      expect(r.isError, isFalse, reason: r.content);
      expect(probed, ['unrar']);
    });
  });

  group('argv per format', () {
    test('7z list: l -ba', () async {
      String? exe;
      List<String>? args;
      final r = await tool(
        probe: (_) async => true,
        runner: (e, a) async {
          exe = e;
          args = a;
          return ProcessResult(0, 0, 'nama.txt', '');
        },
      ).run({'operation': 'list', 'format': '7z', 'path': 'arsip.7z'}, ctx());
      expect(r.isError, isFalse, reason: r.content);
      expect(exe, '7z');
      expect(args![0], 'l');
      expect(args![1], '-ba');
      expect(args!.last, endsWith('arsip.7z'));
      expect(r.content, contains('nama.txt'));
    });

    test('7z extract: x -y -o<dest>', () async {
      List<String>? args;
      final r =
          await tool(
            probe: (_) async => true,
            runner: (_, a) async {
              args = a;
              return ProcessResult(0, 0, '', '');
            },
          ).run({
            'operation': 'extract',
            'format': '7z',
            'path': 'arsip.7z',
            'dest': 'hasil',
          }, ctx());
      expect(r.isError, isFalse, reason: r.content);
      expect(args![0], 'x');
      expect(args![1], '-y');
      expect(args![2], '-o${tmp.path}/hasil');
      expect(args!.last, endsWith('arsip.7z'));
    });

    test('7z create: a -y <dest> <src>', () async {
      List<String>? args;
      final r =
          await tool(
            probe: (_) async => true,
            runner: (_, a) async {
              args = a;
              return ProcessResult(0, 0, '', '');
            },
          ).run({
            'operation': 'create',
            'format': '7z',
            'path': 'folder',
            'dest': 'keluar.7z',
          }, ctx());
      expect(r.isError, isFalse, reason: r.content);
      expect(args![0], 'a');
      expect(args![1], '-y');
      expect(args![2], '${tmp.path}/keluar.7z');
      expect(args!.last, '${tmp.path}/folder');
    });

    test('unrar extract: x -y <src> <dest>/', () async {
      List<String>? args;
      final r =
          await tool(
            probe: (_) async => true,
            runner: (_, a) async {
              args = a;
              return ProcessResult(0, 0, '', '');
            },
          ).run({
            'operation': 'extract',
            'format': 'rar',
            'path': 'arsip.7z',
            'dest': 'hasil-rar',
          }, ctx());
      expect(r.isError, isFalse, reason: r.content);
      expect(args![0], 'x');
      expect(args![1], '-y');
      expect(args![2], endsWith('arsip.7z'));
      expect(args![3], '${tmp.path}/hasil-rar/');
    });

    test('zstd create: -f <src> -o <dest>', () async {
      List<String>? args;
      final r =
          await tool(
            probe: (_) async => true,
            runner: (_, a) async {
              args = a;
              return ProcessResult(0, 0, '', '');
            },
          ).run({
            'operation': 'create',
            'format': 'zst',
            'path': 'data.txt',
            'dest': 'data.txt.zst',
          }, ctx());
      expect(r.isError, isFalse, reason: r.content);
      expect(args![0], '-f');
      expect(args!.contains('-d'), isFalse);
      expect(args!.last, '${tmp.path}/data.txt.zst');
    });

    test('zstd extract: -d -f <src> -o <dest>', () async {
      File('${tmp.path}/data.txt.zst').writeAsBytesSync([1, 2, 3]);
      List<String>? args;
      final r =
          await tool(
            probe: (_) async => true,
            runner: (_, a) async {
              args = a;
              return ProcessResult(0, 0, '', '');
            },
          ).run({
            'operation': 'extract',
            'format': 'zst',
            'path': 'data.txt.zst',
            'dest': 'data.txt',
          }, ctx());
      expect(r.isError, isFalse, reason: r.content);
      expect(args![0], '-d');
      expect(args![1], '-f');
      expect(args!.last, '${tmp.path}/data.txt');
    });
  });

  group('kegagalan proses', () {
    test('exit code != 0 → error dengan stderr terpotong', () async {
      final r = await tool(
        probe: (_) async => true,
        runner: (_, __) async => ProcessResult(0, 2, '', 'corrupt archive'),
      ).run({'operation': 'list', 'format': '7z', 'path': 'arsip.7z'}, ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('kode 2'));
      expect(r.content, contains('corrupt archive'));
    });

    test('timeout → error jelas', () async {
      final r = await tool(
        probe: (_) async => true,
        runner: (_, __) async => throw TimeoutException('timeout'),
      ).run({'operation': 'list', 'format': '7z', 'path': 'arsip.7z'}, ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('timeout'));
    });

    test('dest di luar workspace ditolak', () async {
      final r =
          await tool(
            probe: (_) async => true,
            runner: (_, __) async => ProcessResult(0, 0, '', ''),
          ).run({
            'operation': 'extract',
            'format': '7z',
            'path': 'arsip.7z',
            'dest': '../kabur',
          }, ctx());
      expect(r.isError, isTrue);
      expect(r.content, contains('di luar workspace'));
    });
  });
}
