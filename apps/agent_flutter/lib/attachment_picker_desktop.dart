// Pemilih file native desktop (docs/80) TANPA dependency baru: memanggil
// dialog bawaan OS via `Process.run` (zenity / osascript / PowerShell) lalu
// membaca byte file lokal. Validasi identik dengan web (4 file, 2 MiB/file,
// mime allowlist) — sinkron dengan allowlist daemon.
//
// Fail-jujur: dialog tidak tersedia / dibatalkan / file gagal dibaca →
// `AttachmentPickerException` berbahasa Indonesia (SnackBar), pengguna tetap
// bisa memakai referensi `@file:` dari P3. Runner dapat disuntik untuk test.

import 'dart:io';
import 'dart:typed_data';

import 'attachment_picker_model.dart';

/// Fungsi pembuka proses; disuntik pada test agar deterministik.
typedef AttachmentProcessRunner = Future<ProcessResult> Function(
  String executable,
  List<String> args,
);

Future<ProcessResult> _defaultRunner(
  String executable,
  List<String> args,
) =>
    Process.run(executable, args);

/// Pilih lampiran lewat dialog native desktop. Return kosong saat pengguna
/// membatalkan dialog. [platformOverride] hanya untuk test deterministik —
/// produksi selalu memakai `Platform.operatingSystem`.
Future<List<PickedAttachment>> pickChatAttachments({
  AttachmentProcessRunner runner = _defaultRunner,
  String? platformOverride,
}) async {
  switch (platformOverride ?? Platform.operatingSystem) {
    case 'macos':
      return _pickMacos(runner);
    case 'windows':
      return _pickWindows(runner);
    case 'linux':
      return _pickLinux(runner);
    default:
      throw AttachmentPickerException(
        'Pemilih file belum didukung di platform "${Platform.operatingSystem}"; '
        'tempel referensi @file:<path> di pesan untuk menyertakan file.',
      );
  }
}

Future<List<PickedAttachment>> _pickMacos(
  AttachmentProcessRunner runner,
) async {
  // `POSIX path of` atas hasil `choose file` multi-pilihan mencetak satu
  // path per baris. Batal → error -128 (userCanceledErr).
  final result = await runner('osascript', const [
    '-e',
    'POSIX path of (choose file with multiple selections allowed)',
  ]);
  if (result.exitCode != 0) {
    final err = '${result.stderr}';
    if (err.contains('-128')) return const [];
    throw AttachmentPickerException(
      'Dialog pemilih file gagal dijalankan; tempel referensi @file:<path> '
      'di pesan untuk menyertakan file.',
    );
  }
  return _attachmentsFromPaths(_lines('${result.stdout}'));
}

Future<List<PickedAttachment>> _pickWindows(
  AttachmentProcessRunner runner,
) async {
  final result = await runner('powershell', const [
    '-NoProfile',
    '-STA',
    '-Command',
    'Add-Type -AssemblyName System.Windows.Forms; '
        r'$d = New-Object System.Windows.Forms.OpenFileDialog; '
        r'$d.Multiselect = $true; '
        r'if ($d.ShowDialog() -eq "OK") { $d.FileNames }',
  ]);
  if (result.exitCode != 0) {
    throw AttachmentPickerException(
      'Dialog pemilih file gagal dijalankan; tempel referensi @file:<path> '
      'di pesan untuk menyertakan file.',
    );
  }
  return _attachmentsFromPaths(_lines('${result.stdout}'));
}

Future<List<PickedAttachment>> _pickLinux(
  AttachmentProcessRunner runner,
) async {
  // Pemisah newline (bukan default `|`) agar path dengan karakter aneh tetap
  // aman diparse. Batal → exit code 1 dengan stdout kosong.
  final result = await runner('zenity', const [
    '--file-selection',
    '--multiple',
    '--separator=\n',
  ]);
  if (result.exitCode != 0) {
    if ('${result.stdout}'.trim().isEmpty) return const [];
    throw AttachmentPickerException(
      'Dialog pemilih file gagal dijalankan; tempel referensi @file:<path> '
      'di pesan untuk menyertakan file.',
    );
  }
  return _attachmentsFromPaths(_lines('${result.stdout}'));
}

Iterable<String> _lines(String raw) => raw
    .split('\n')
    // OS dialogs return CRLF on Windows. Remove only the framing CR; do not
    // trim path text because leading/trailing spaces are valid filename data.
    .map((line) => line.endsWith('\r')
        ? line.substring(0, line.length - 1)
        : line)
    .where((line) => line.isNotEmpty);

Future<List<PickedAttachment>> _attachmentsFromPaths(
  Iterable<String> paths,
) async {
  final pathsList = paths.toList();
  if (pathsList.isEmpty) return const [];
  if (pathsList.length > attachmentMaxFiles) {
    throw AttachmentPickerException(
      'Maksimum $attachmentMaxFiles lampiran per pesan '
      '(dipilih ${pathsList.length}).',
    );
  }
  final out = <PickedAttachment>[];
  for (final path in pathsList) {
    final file = File(path);
    if (!file.existsSync()) {
      throw AttachmentPickerException('"$path" tidak ditemukan.');
    }
    final name = file.uri.pathSegments.last;
    try {
      final mime = attachmentMimeForName(name.trimRight());
      if (!attachmentMimeAllowed(mime)) {
        throw AttachmentPickerException(
          '"$name": tipe file tidak didukung. Yang didukung: teks/*.txt/'
          'md/json/yaml/toml/code, image png/jpeg/gif/webp.',
        );
      }

      // Check metadata before opening content, then enforce the same bound
      // while streaming to handle a file that grows after the length check.
      final length = await file.length();
      if (length > attachmentMaxBytes) {
        throw AttachmentPickerException(
          '"$name" terlalu besar ($length byte); '
          'maksimum $attachmentMaxBytes byte (2 MiB).',
        );
      }
      final builder = BytesBuilder(copy: false);
      var total = 0;
      await for (final chunk in file.openRead()) {
        total += chunk.length;
        if (total > attachmentMaxBytes) {
          throw AttachmentPickerException(
            '"$name" terlalu besar (lebih dari $attachmentMaxBytes byte); '
            'maksimum $attachmentMaxBytes byte (2 MiB).',
          );
        }
        builder.add(chunk);
      }
      out.add(PickedAttachment.fromBytes(
        name,
        builder.takeBytes(),
        mimeHint: mime,
      ));
    } on AttachmentPickerException {
      rethrow;
    } on Object {
      throw AttachmentPickerException('"$name" gagal dibaca.');
    }
  }
  return out;
}
