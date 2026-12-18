import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

/// Roundtrip arsip pure-Dart: zip_archive (buat) → unzip_archive (bongkar)
/// untuk semua format yang didukung, plus guard fail-closed.
void main() {
  late Directory tmp;

  ToolContext ctx() => ToolContext(
    session: Session(id: 's', channel: 'cli', userKey: 'u'),
    workspacePath: tmp.path,
  );

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('tiko-archive-test');
    final src = Directory('${tmp.path}/proyek');
    await src.create(recursive: true);
    await Directory('${src.path}/src').create();
    File('${src.path}/README.md').writeAsStringSync('# Halo\nisi\n');
    File('${src.path}/src/main.dart').writeAsStringSync('void main() {}\n');
    File('${src.path}/data.bin').writeAsBytesSync(List.filled(2048, 7));
  });

  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  group('zip_archive: create semua format multi-file', () {
    for (final ext in [
      '.zip',
      '.tar',
      '.tar.gz',
      '.tgz',
      '.tar.bz2',
      '.tbz2',
      '.tar.xz',
      '.txz',
    ]) {
      test('folder → $ext lalu unzip_archive kembali utuh', () async {
        final zip = ZipArchiveTool(workspaceRoot: tmp.path);
        final created = await zip.run({
          'source': 'proyek',
          'dest': 'arsip$ext',
        }, ctx());
        expect(created.isError, isFalse, reason: created.content);
        expect(File('${tmp.path}/arsip$ext').existsSync(), isTrue);

        final unzip = UnzipArchiveTool(workspaceRoot: tmp.path);
        final extracted = await unzip.run({
          'path': 'arsip$ext',
          'dest': 'hasil$ext',
        }, ctx());
        expect(extracted.isError, isFalse, reason: extracted.content);
        expect(
          File('${tmp.path}/hasil$ext/src/main.dart').readAsStringSync(),
          'void main() {}\n',
        );
        expect(File('${tmp.path}/hasil$ext/data.bin').lengthSync(), 2048);
      });
    }
  });

  group('zip_archive: kompresi single-file', () {
    for (final ext in ['.gz', '.bz2', '.xz', '.lzma']) {
      test('file → $ext lalu unzip_archive kembali utuh', () async {
        File('${tmp.path}/catatan.md').writeAsStringSync('isi catatan\n');
        final zip = ZipArchiveTool(workspaceRoot: tmp.path);
        final created = await zip.run({
          'source': 'catatan.md',
          'dest': 'catatan.md$ext',
        }, ctx());
        expect(created.isError, isFalse, reason: created.content);
        expect(File('${tmp.path}/catatan.md$ext').existsSync(), isTrue);

        final unzip = UnzipArchiveTool(workspaceRoot: tmp.path);
        final extracted = await unzip.run({
          'path': 'catatan.md$ext',
          'dest': 'hasil-catatan.md',
        }, ctx());
        expect(extracted.isError, isFalse, reason: extracted.content);
        expect(
          File('${tmp.path}/hasil-catatan.md').readAsStringSync(),
          'isi catatan\n',
        );
      });
    }

    test('folder dengan dest single-file ditolak', () async {
      final zip = ZipArchiveTool(workspaceRoot: tmp.path);
      final res = await zip.run({
        'source': 'proyek',
        'dest': 'proyek.gz',
      }, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('satu file'));
    });
  });

  group('zip_archive: guard fail-closed', () {
    test('source di luar workspace ditolak', () async {
      final res = await ZipArchiveTool(
        workspaceRoot: tmp.path,
      ).run({'source': '../rahasia', 'dest': 'a.zip'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('di luar workspace'));
    });

    test('dest dengan ekstensi tak dikenal ditolak', () async {
      final res = await ZipArchiveTool(
        workspaceRoot: tmp.path,
      ).run({'source': 'proyek', 'dest': 'arsip.7z'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('format tujuan tidak dikenal'));
      expect(res.content, contains('archive_external'));
    });

    test('file tujuan yang sudah ada tidak ditimpa', () async {
      File('${tmp.path}/ada.zip').writeAsStringSync('lama');
      final res = await ZipArchiveTool(
        workspaceRoot: tmp.path,
      ).run({'source': 'proyek', 'dest': 'ada.zip'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('sudah ada'));
      expect(File('${tmp.path}/ada.zip').readAsStringSync(), 'lama');
    });

    test('folder kosong ditolak', () async {
      Directory('${tmp.path}/kosong').createSync();
      final res = await ZipArchiveTool(
        workspaceRoot: tmp.path,
      ).run({'source': 'kosong', 'dest': 'kosong.zip'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('tidak berisi file'));
    });
  });

  group('unzip_archive: guard', () {
    test('path di luar workspace ditolak', () async {
      final res = await UnzipArchiveTool(
        workspaceRoot: tmp.path,
      ).run({'path': '../evil.zip'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('di luar workspace'));
    });

    test('format tidak dikenal menolak dengan daftar format', () async {
      File('${tmp.path}/bogus.rar').writeAsStringSync('RARbukan-asli');
      final res = await UnzipArchiveTool(
        workspaceRoot: tmp.path,
      ).run({'path': 'bogus.rar'}, ctx());
      expect(res.isError, isTrue);
      expect(res.content, contains('tidak didukung'));
      expect(res.content, contains('archive_external'));
    });
  });
}
