// docs/80 — pemilih lampiran desktop: parser output dialog native OS +
// validasi bersama model (jumlah/ukuran/mime), tanpa dialog sungguhan.
// Runner disuntik agar deterministik; File asli hanya disentuh untuk path
// yang ada di sandbox test (temp dir).
import 'dart:io';

import 'package:agent_flutter/attachment_picker_desktop.dart';
import 'package:agent_flutter/attachment_picker_model.dart';
import 'package:flutter_test/flutter_test.dart';

ProcessResult ok(String stdout) => ProcessResult(0, 0, stdout, '');
ProcessResult canceled(String stderr) => ProcessResult(0, 1, '', stderr);

Future<(List<PickedAttachment>, List<String>)> pickWith(
  ProcessResult result, {
  String platform = 'linux',
}) async {
  final commands = <String>[];
  final out = await pickChatAttachments(
    runner: (exe, args) async {
      commands.add('$exe ${args.join(' ')}');
      return result;
    },
    platformOverride: platform,
  );
  return (out, commands);
}

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tiko_attach_desktop_');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  File write(String name, String content) {
    final f = File('${temp.path}/$name');
    f.writeAsStringSync(content);
    return f;
  }

  group('validasi bersama (model)', () {
    test('mime dari ekstensi; ekstensi tak dikenal ditolak', () {
      final a = PickedAttachment.fromBytes('catatan.md', [1, 2, 3]);
      expect(a.mime, 'text/plain');
      expect(
        () => PickedAttachment.fromBytes('arsip.zip', [1]),
        throwsA(isA<AttachmentPickerException>()),
      );
    });

    test('ukuran melebihi 2 MiB ditolak dengan pesan Indonesia', () {
      expect(
        () => PickedAttachment.fromBytes(
          'besar.txt',
          List.filled(attachmentMaxBytes + 1, 65),
        ),
        throwsA(
          isA<AttachmentPickerException>().having(
            (e) => e.message,
            'message',
            contains('terlalu besar'),
          ),
        ),
      );
    });

    test('mime platform (hint) dipakai bila ada dan tetap divalidasi', () {
      final a = PickedAttachment.fromBytes('snapshot', [1, 2, 3],
          mimeHint: 'image/png');
      expect(a.mime, 'image/png');
      expect(
        () => PickedAttachment.fromBytes('video', [1], mimeHint: 'video/mp4'),
        throwsA(isA<AttachmentPickerException>()),
      );
    });
  });

  group('desktop per platform', () {
    test('macOS: osascript multi-pilihan diparse per baris', () async {
      final f1 = write('a.txt', 'isi a');
      final f2 = write('b.md', 'isi b');
      final (out, commands) = await pickWith(
        ok('${f1.path}\n${f2.path}\n'),
        platform: 'macos',
      );
      expect(out.length, 2);
      expect(out[0].name, 'a.txt');
      expect(out[0].mime, 'text/plain');
      expect(out[1].name, 'b.md');
      expect(commands.single, startsWith('osascript'));
    });

    test('macOS: batal (error -128) → daftar kosong, bukan error', () async {
      final (out, _) = await pickWith(
        canceled('User canceled. (-128)'),
        platform: 'macos',
      );
      expect(out, isEmpty);
    });

    test('linux: zenity exit 1 + stdout kosong → batal', () async {
      final (out, commands) = await pickWith(
        ProcessResult(0, 1, '', ''),
        platform: 'linux',
      );
      expect(out, isEmpty);
      expect(commands.single, startsWith('zenity'));
    });

    test('linux: separator newline diparse; > 4 file ditolak', () async {
      for (var i = 0; i < 5; i++) {
        write('f$i.txt', 'x');
      }
      final stdout =
          List.generate(5, (i) => '${temp.path}/f$i.txt').join('\n');
      expect(
        () => pickChatAttachments(
          runner: (_, __) async => ok('$stdout\n'),
          platformOverride: 'linux',
        ),
        throwsA(
          isA<AttachmentPickerException>().having(
            (e) => e.message,
            'message',
            contains('Maksimum 4'),
          ),
        ),
      );
    });

    test('linux: file teks dibaca dan di-encode base64', () async {
      final f = write('c.json', '{"a": 1}');
      final (out, _) = await pickWith(ok('${f.path}\n'), platform: 'linux');
      expect(out.single.mime, 'application/json');
      expect(out.single.dataBase64, isNotEmpty);
    });

    test('windows: powershell dipanggil dan path CRLF diparse', () async {
      final f = write('w.txt', 'isi');
      final (out, commands) = await pickWith(
        ok('${f.path}\r\n'),
        platform: 'windows',
      );
      expect(out.single.name, 'w.txt');
      expect(commands.single, startsWith('powershell'));
    });


    test('nama file dengan spasi awal/akhir tidak di-trim dari path dialog', () async {
      if (Platform.isWindows) return;
      final f = write(' catatan dengan spasi.txt ', 'isi');
      final (out, _) = await pickWith(
        ok('${f.path}\n'),
        platform: 'linux',
      );
      expect(out.single.name, ' catatan dengan spasi.txt ');
      expect(out.single.dataBase64, isNotEmpty);
    });

    test('file lebih besar dari batas ditolak sebelum seluruhnya dibaca', () async {
      final f = File('${temp.path}/besar.txt')
        ..writeAsBytesSync(List<int>.filled(attachmentMaxBytes + 1, 65));
      expect(
        () => pickChatAttachments(
          runner: (_, __) async => ok('${f.path}\n'),
          platformOverride: 'linux',
        ),
        throwsA(
          isA<AttachmentPickerException>().having(
            (e) => e.message,
            'message',
            contains('terlalu besar'),
          ),
        ),
      );
    });

    test('path yang hilang → pesan jujur', () async {
      expect(
        () => pickChatAttachments(
          runner: (_, __) async => ok('${temp.path}/tak-ada.txt\n'),
          platformOverride: 'linux',
        ),
        throwsA(
          isA<AttachmentPickerException>().having(
            (e) => e.message,
            'message',
            contains('tidak ditemukan'),
          ),
        ),
      );
    });
  });
}
