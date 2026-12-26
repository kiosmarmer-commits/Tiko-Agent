import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:agent_core/agent_core.dart';
import 'package:archive/archive.dart';
import 'package:lzma/src/lzma.dart' as lzma_impl;
import 'package:path/path.dart' as p;

import 'path_safety.dart';

/// A.2 — `unzip_archive`: ekstrak arsip di dalam workspace dengan
/// batasan aman (anti path traversal, anti zip bomb). Agent lain (mis. user
/// upload zip proyek via gateway) maupun turn agent biasa memakai tool ini
/// untuk membongkar arsip lalu menjelajah isinya seperti folder biasa.
///
/// Format didukung (pure Dart, package `archive` + `lzma`):
/// - Arsip multi-file: .zip, .tar, .tar.gz/.tgz, .tar.bz2/.tbz2/.tbz,
///   .tar.xz/.txz
/// - Kompresi single-file: .gz, .bz2, .xz, .lzma (hasilnya satu file
///   bernama ekstensi yang dilepas, ditulis ke folder dest)
///
/// Format di luar kemampuan pure-Dart (.7z, .rar, .zst) ditolak dengan
/// pesan jujur yang mengarah ke tool `archive_external`.
///
/// Prinsip keamanan (mengikuti PRD #8 / PathSafety):
/// - path arsip dan tujuan HARUS berada di dalam workspace root.
/// - entry dengan nama absolut atau `..` ditolak; symlink tidak dibuat.
/// - Batas: 500 entry, 16 MiB per entry, 64 MiB total ter-ekspansi —
///   lebih dari itu ekstraksi berhenti dengan penanda jujur.
class UnzipArchiveTool implements Tool {
  UnzipArchiveTool({required this.workspaceRoot});

  final String workspaceRoot;

  static const maxEntries = 500;
  static const maxPerEntryBytes = 16 * 1024 * 1024;
  static const maxTotalBytes = 64 * 1024 * 1024;
  static const listingCount = 50;

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'unzip_archive',
    description:
        'Ekstrak arsip di dalam workspace ke folder tujuan (default: '
        'folder `<nama-arsip>/` di sebelah berkas). Format: .zip, .tar, '
        '.tar.gz/.tgz, .tar.bz2/.tbz2, .tar.xz/.txz, serta kompresi '
        'single-file .gz/.bz2/.xz/.lzma. Entry berbahaya (path '
        'traversal) dan arsip bomb dibatasi.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'path': {
          'type': 'string',
          'description': 'Path arsip relatif workspace.',
        },
        'dest': {
          'type': 'string',
          'description':
              'Folder tujuan relatif workspace '
              '(opsional; default `<nama-arsip>/`).',
        },
      },
      'required': ['path'],
    },
    risk: 'medium',
    timeoutSec: 120,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final rel = (args['path'] as String?)?.trim() ?? '';
    if (rel.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'error: path kosong',
        isError: true,
      );
    }
    final zipResolved = PathSafety.resolveInRoot(workspaceRoot, rel);
    if (zipResolved == null) {
      return ToolResult(
        callId: '',
        content: 'error: path di luar workspace atau tidak valid: $rel',
        isError: true,
      );
    }
    final zipFile = File(zipResolved);
    if (!zipFile.existsSync()) {
      return ToolResult(
        callId: '',
        content: 'error: file tidak ditemukan: $rel',
        isError: true,
      );
    }

    final destRel = (args['dest'] as String?)?.trim() ?? '';
    // Default folder: nama arsip tanpa ekstensi kompresi/arsip.
    final baseLower = zipResolved.toLowerCase();
    final String defaultDir;
    if (baseLower.endsWith('.tar.gz') ||
        baseLower.endsWith('.tar.bz2') ||
        baseLower.endsWith('.tar.xz')) {
      defaultDir = zipResolved.substring(0, zipResolved.length - 7);
    } else if (baseLower.endsWith('.tgz') ||
        baseLower.endsWith('.tbz2') ||
        baseLower.endsWith('.tbz') ||
        baseLower.endsWith('.txz')) {
      defaultDir = zipResolved.substring(0, zipResolved.length - 4);
    } else {
      defaultDir = p.withoutExtension(zipResolved);
    }
    final destPath = destRel.isEmpty
        ? defaultDir
        : p.join(p.dirname(zipResolved), destRel);
    final destResolved = PathSafety.resolveInRoot(workspaceRoot, destPath);
    if (destResolved == null) {
      return ToolResult(
        callId: '',
        content: 'error: dest di luar workspace atau tidak valid: $destRel',
        isError: true,
      );
    }

    // Kompresi single-file (.gz/.bz2/.xz/.lzma): hasilnya satu file.
    final single = _singleFileCodec(rel);
    if (single != null) {
      return _extractSingleFile(
        zipFile,
        zipResolved,
        rel,
        destResolved,
        destRel,
        single,
      );
    }

    try {
      final files = _readEntries(zipFile, rel).where((e) => e.isFile).toList();
      if (files.isEmpty) {
        return const ToolResult(
          callId: '',
          content: 'Arsip kosong (tidak ada file entry).',
        );
      }
      final destDir = Directory(destResolved);
      destDir.createSync(recursive: true);
      final listing = <String>[];
      var total = 0;
      var written = 0;
      var truncated = false;
      var rejected = 0;
      for (final entry in files) {
        if (written >= maxEntries) {
          truncated = true;
          break;
        }
        final unsafe =
            entry.name.startsWith('/') ||
            entry.name.startsWith(r'\\') ||
            entry.name.contains('..') ||
            p.isAbsolute(entry.name);
        if (unsafe) {
          rejected++;
          continue;
        }
        if (entry.size < 0 || entry.size > maxPerEntryBytes) {
          truncated = true;
          continue;
        }
        total += entry.size;
        if (total > maxTotalBytes) {
          truncated = true;
          continue;
        }
        final target = p.normalize(p.join(destResolved, entry.name));
        if (!p.isWithin(destResolved, target) ||
            _hasLink(destResolved, target)) {
          rejected++;
          continue;
        }
        final bytes = entry.content as List<int>;
        File(target)
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes, flush: true);
        written++;
        if (listing.length < listingCount) listing.add(entry.name);
      }
      final buf = StringBuffer()
        ..writeln(
          'Diekstrak $written/${files.length} entry dari ${p.basename(rel)} '
          'ke "$destRel${destRel.isEmpty ? p.basename(defaultDir) : ''}":',
        );
      for (final l in listing) {
        buf.writeln('- $l');
      }
      if (listing.length < listingCount && written > listing.length) {
        buf.writeln('- ... dan ${written - listing.length} entry lainnya');
      }
      if (rejected > 0) {
        buf.writeln('[DITOLAK: $rejected entry tidak aman / path traversal]');
      }
      if (truncated) {
        buf.writeln(
          '[Berhenti di batas aman: maks $maxEntries entry, '
          '${maxTotalBytes ~/ (1024 * 1024)} MiB total ter-ekspansi]',
        );
      }
      return ToolResult(callId: '', content: buf.toString());
    } catch (e) {
      return ToolResult(
        callId: '',
        content: 'error: gagal mengekstrak arsip ($e)',
        isError: true,
      );
    }
  }

  /// Ekstraksi single-file (.gz/.bz2/.xz/.lzma): decode byte penuh (dengan
  /// batas [maxTotalBytes] anti-bomb) lalu tulis atomik ke satu file
  /// tujuan — `dest` bila diset, else nama arsip dengan ekstensi dilepas.
  Future<ToolResult> _extractSingleFile(
    File zipFile,
    String archivePath,
    String rel,
    String destResolved,
    String destRel,
    _SingleCodec single,
  ) async {
    if (zipFile.lengthSync() > maxTotalBytes) {
      return ToolResult(
        callId: '',
        content: 'error: arsip melebihi batas $maxTotalBytes byte (anti-bomb)',
        isError: true,
      );
    }
    final bytes = zipFile.readAsBytesSync();
    final List<int> plain;
    try {
      _validateSignature(rel.toLowerCase(), bytes);
      plain = single.decode(bytes);
    } on FormatException catch (e) {
      return ToolResult(
        callId: '',
        content: 'error: gagal dekompresi $rel: $e',
        isError: true,
      );
    } on ArgumentError catch (e) {
      return ToolResult(
        callId: '',
        content: 'error: gagal dekompresi $rel: ${e.message}',
        isError: true,
      );
    }
    if (plain.length > maxTotalBytes) {
      return ToolResult(
        callId: '',
        content:
            'error: hasil dekompresi ${plain.length} byte melebihi '
            'batas aman $maxTotalBytes (anti-bomb)',
        isError: true,
      );
    }
    final defaultTarget = p.join(
      p.dirname(archivePath),
      p.withoutExtension(p.basename(archivePath)),
    );
    final targetPath = destRel.isNotEmpty ? destResolved : defaultTarget;
    final target = PathSafety.resolveInRoot(workspaceRoot, targetPath);
    if (target == null) {
      return const ToolResult(
        callId: '',
        content: 'error: path tujuan tidak valid',
        isError: true,
      );
    }
    final outFile = File(target);
    if (outFile.existsSync()) {
      return const ToolResult(
        callId: '',
        content:
            'error: file tujuan sudah ada (fail-closed, hapus dulu '
            'bila ingin menimpa)',
        isError: true,
      );
    }
    await outFile.parent.create(recursive: true);
    final tmp = File('$target.${Random.secure().nextInt(1 << 32)}.part');
    tmp.createSync(exclusive: true);
    await tmp.writeAsBytes(plain, flush: true);
    await tmp.rename(target);
    return ToolResult(
      callId: '',
      content:
          'Diekstrak 1 file dari ${p.basename(rel)} → '
          '${_displayRel(workspaceRoot, target)} (${plain.length} byte)',
    );
  }
}

/// True bila [base] atau komponen di bawahnya menuju [target] adalah symlink.
bool _hasLink(String base, String target) {
  var current = base;
  if (FileSystemEntity.isLinkSync(current)) return true;
  for (final part in p.split(p.relative(target, from: base))) {
    current = p.join(current, part);
    if (FileSystemEntity.isLinkSync(current)) return true;
  }
  return false;
}

/// Gunzip bertahap; berhenti begitu keluaran melewati [max] byte.
List<int> _gunzipBounded(List<int> bytes, int max) {
  final out = _BoundedSink(max);
  final input = gzip.decoder.startChunkedConversion(out);
  for (var i = 0; i < bytes.length; i += 4096) {
    input.add(bytes.sublist(i, i + 4096 < bytes.length ? i + 4096 : bytes.length));
  }
  input.close();
  return out.data.takeBytes();
}

class _BoundedSink extends ByteConversionSink {
  _BoundedSink(this.max);

  final int max;
  final data = BytesBuilder();

  @override
  void add(List<int> chunk) {
    if (data.length + chunk.length > max) {
      throw FormatException('hasil dekompresi melebihi batas $max byte (anti-bomb)');
    }
    data.add(chunk);
  }

  @override
  void close() {}
}

/// Dekompresi satu format dengan batas keluaran [max] byte.
List<int> decodeBounded(String ext, List<int> bytes, int max) {
  if (ext == '.gz') return _gunzipBounded(bytes, max);
  try {
    if (ext == '.bz2') {
      return BZip2Decoder().decodeBytes(bytes, maxOutputSize: max);
    }
    if (ext == '.xz') {
      return XZDecoder().decodeBytes(bytes, maxOutputSize: max);
    }
    return _unlzmaBounded(bytes, max);
  } on FormatException {
    rethrow;
  } catch (e) {
    throw FormatException('gagal atau melebihi batas $max byte (anti-bomb): $e');
  }
}

List<int> _unlzmaBounded(List<int> bytes, int max) {
  if (bytes.length < 13) {
    throw const FormatException('berkas .lzma terlalu pendek');
  }
  // Ukuran kamus dialokasikan di awal, jadi harus dibatasi juga.
  final dictionary =
      bytes[1] | (bytes[2] << 8) | (bytes[3] << 16) | (bytes[4] << 24);
  if (dictionary > UnzipArchiveTool.maxTotalBytes) {
    throw const FormatException('kamus LZMA terlalu besar (anti-bomb)');
  }
  final out = _BoundedLzmaOut(max);
  lzma_impl.decompress(lzma_impl.InStream(bytes), out);
  return out.sink.data.takeBytes();
}

class _BoundedLzmaOut extends lzma_impl.OutStream {
  _BoundedLzmaOut(int max) : sink = _BoundedSink(max);

  final _BoundedSink sink;

  @override
  void write(int value) => sink.add([value]);

  @override
  void writeBlock(List<int> buffer, int offset, int size) {
    if (size > 0) sink.add(buffer.sublist(offset, offset + size));
  }
}

/// ZipDecoder membaca target symlink saat decode, jadi ukurannya dicek dulu.
void checkZipSymlinks(List<int> bytes) {
  for (var i = 0; i + 46 <= bytes.length; i++) {
    if (bytes[i] != 0x50 ||
        bytes[i + 1] != 0x4B ||
        bytes[i + 2] != 1 ||
        bytes[i + 3] != 2) {
      continue;
    }
    final unix = bytes[i + 5] == 3;
    final type = (bytes[i + 40] | (bytes[i + 41] << 8)) & 0xF000;
    if (!unix || type != 0xA000) continue;
    final size = bytes[i + 24] |
        (bytes[i + 25] << 8) |
        (bytes[i + 26] << 16) |
        (bytes[i + 27] << 24);
    if (size > 4096) {
      throw const FormatException('symlink zip terlalu besar (anti-bomb)');
    }
  }
}

String _displayRel(String root, String absolute) {
  if (absolute.startsWith('$root/')) {
    return absolute.substring(root.length + 1);
  }
  return absolute;
}

/// Codec dekompresi single-file: [ext] dipakai untuk nama output default.
class _SingleCodec {
  const _SingleCodec(this.ext, this.decode);

  final String ext;
  final List<int> Function(List<int> bytes) decode;
}

/// Validasi signature byte sebelum decode. Decoder `archive` 4.x tidak
/// lagi melempar exception untuk input sampah (mengembalikan arsip kosong,
/// fail-open), sehingga fail-closed divalidasi manual di sini. Melempar
/// [FormatException] bila signature tidak cocok.
void _validateSignature(String lower, List<int> bytes) {
  bool hasMagic(List<int> magic) {
    if (bytes.length < magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (bytes[i] != magic[i]) return false;
    }
    return true;
  }

  if (lower.endsWith('.zip')) {
    final pk =
        hasMagic([0x50, 0x4B]) &&
        bytes.length >= 4 &&
        (bytes[2] == 3 || bytes[2] == 5 || bytes[2] == 7);
    if (!pk) {
      throw const FormatException(
        'bukan arsip .zip valid (signature PK tidak ditemukan)',
      );
    }
    return;
  }
  if (lower.endsWith('.tar.gz') ||
      lower.endsWith('.tgz') ||
      (lower.endsWith('.gz') && !lower.endsWith('.tar.gz'))) {
    if (!hasMagic([0x1F, 0x8B])) {
      throw const FormatException(
        'bukan arsip .gz valid (signature gzip 1F 8B tidak ditemukan)',
      );
    }
    return;
  }
  if (lower.endsWith('.tar.bz2') ||
      lower.endsWith('.tbz2') ||
      lower.endsWith('.tbz') ||
      (lower.endsWith('.bz2') && !lower.endsWith('.tar.bz2'))) {
    if (!hasMagic([0x42, 0x5A, 0x68])) {
      throw const FormatException(
        'bukan arsip .bz2 valid (signature BZh tidak ditemukan)',
      );
    }
    return;
  }
  if (lower.endsWith('.tar.xz') ||
      lower.endsWith('.txz') ||
      (lower.endsWith('.xz') && !lower.endsWith('.tar.xz'))) {
    if (!hasMagic([0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00])) {
      throw const FormatException(
        'bukan arsip .xz valid (signature xz FD 37 7A 58 5A 00 tidak ditemukan)',
      );
    }
    return;
  }
  if (lower.endsWith('.tar')) {
    if (!_tarHeaderValid(bytes)) {
      throw const FormatException(
        'bukan arsip .tar valid (checksum header 512 byte pertama salah)',
      );
    }
    return;
  }
  // .lzma tidak punya magic byte; dekoder lzma menolak input tidak valid.
}

/// Header tar valid: blok pertama 512 byte punya checksum ustar yang cocok,
/// atau seluruhnya nol (arsip kosong / end-of-archive).
bool _tarHeaderValid(List<int> bytes) {
  if (bytes.length < 512) return false;
  final block = bytes.sublist(0, 512);
  var allZero = true;
  var sum = 0;
  for (var i = 0; i < 512; i++) {
    if (block[i] != 0) allZero = false;
    sum += (i >= 148 && i < 156) ? 32 : block[i];
  }
  if (allZero) return true;
  final chkField = String.fromCharCodes(block.sublist(148, 156));
  final nul = chkField.indexOf('\x00');
  final expected = int.tryParse(
    nul >= 0 ? chkField.substring(0, nul) : chkField.trim(),
    radix: 8,
  );
  return expected != null && expected == sum;
}

_SingleCodec? _singleFileCodec(String rel) {
  final lower = rel.toLowerCase();
  if (lower.endsWith('.gz') && !lower.endsWith('.tar.gz')) {
    return _SingleCodec(
      '.gz',
      (b) => _gunzipBounded(b, UnzipArchiveTool.maxTotalBytes),
    );
  }
  if (lower.endsWith('.bz2') && !lower.endsWith('.tar.bz2')) {
    return _SingleCodec('.bz2', (b) => decodeBounded('.bz2', b, UnzipArchiveTool.maxTotalBytes));
  }
  if (lower.endsWith('.xz') && !lower.endsWith('.tar.xz')) {
    return _SingleCodec('.xz', (b) => decodeBounded('.xz', b, UnzipArchiveTool.maxTotalBytes));
  }
  if (lower.endsWith('.lzma')) {
    return _SingleCodec('.lzma', (b) => decodeBounded('.lzma', b, UnzipArchiveTool.maxTotalBytes));
  }
  return null;
}

/// Decode arsip sesuai ekstensi: .zip, .tar, .tar.gz/.tgz. Format tak
/// dikenal → error jelas (fail-closed). Entry adalah `ArchiveFile` untuk
/// semua format (archive package menyatukan antarmukanya).
List<ArchiveFile> _readEntries(File file, String rel) {
  final lower = rel.toLowerCase();
  if (file.lengthSync() > UnzipArchiveTool.maxTotalBytes) {
    throw const FormatException('arsip terlalu besar (anti-bomb)');
  }
  final bytes = file.readAsBytesSync();
  _validateSignature(lower, bytes);
  if (lower.endsWith('.tar.gz') || lower.endsWith('.tgz')) {
    final gz = _gunzipBounded(bytes, UnzipArchiveTool.maxTotalBytes * 2);
    return TarDecoder().decodeBytes(gz).files.toList();
  }
  if (lower.endsWith('.tar.bz2') ||
      lower.endsWith('.tbz2') ||
      lower.endsWith('.tbz')) {
    final bz2 = decodeBounded('.bz2', bytes, UnzipArchiveTool.maxTotalBytes * 2);
    return TarDecoder().decodeBytes(bz2).files.toList();
  }
  if (lower.endsWith('.tar.xz') || lower.endsWith('.txz')) {
    final xz = decodeBounded('.xz', bytes, UnzipArchiveTool.maxTotalBytes * 2);
    return TarDecoder().decodeBytes(xz).files.toList();
  }
  if (lower.endsWith('.tar')) {
    return TarDecoder().decodeBytes(bytes).files.toList();
  }
  if (lower.endsWith('.zip')) {
    checkZipSymlinks(bytes);
    return ZipDecoder().decodeBytes(bytes).files.toList();
  }
  if (_singleFileCodec(rel) != null) {
    // Dijalankan ulang oleh pemanggil via jalur single-file; jangan sampai
    // arsip tar/zip dengan ekstensi berakhiran .gz diperlakukan salah.
    throw FormatException(
      'arsip kompresi single-file diproses lewat jalur lain: $rel',
    );
  }
  throw FormatException(
    'format arsip tidak didukung: $rel (didukung: .zip, .tar, .tar.gz/.tgz, '
    '.tar.bz2/.tbz2, .tar.xz/.txz, .gz, .bz2, .xz, .lzma — .7z/.rar/.zst '
    'memakai tool archive_external)',
  );
}
