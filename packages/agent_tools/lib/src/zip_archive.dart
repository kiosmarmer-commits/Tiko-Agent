import 'dart:io';
import 'dart:math';

import 'package:agent_core/agent_core.dart';
import 'package:archive/archive.dart';
import 'package:lzma/lzma.dart' as lzma_codec;
import 'package:path/path.dart' as p;

import 'path_safety.dart';

/// `zip_archive` — kebalikan `unzip_archive`: membuat arsip/kompresi dari
/// file atau folder di dalam workspace. Semua format pure Dart (package
/// `archive` + `lzma`, tanpa biner eksternal):
/// - Arsip multi-file: .zip, .tar, .tar.gz/.tgz, .tar.bz2/.tbz2, .tar.xz/.txz
/// - Kompresi single-file: .gz, .bz2, .xz, .lzma (sumber wajib satu file)
///
/// Keamanan (mengikuti unzip_archive / PRD #8): sumber dan tujuan dijail
/// workspace (PathSafety), batas anti-bomb di sisi input (maks 500 entry,
/// 16 MiB per entry, 64 MiB total — sama dengan batas ekstraksi), format
/// ditentukan dari ekstensi tujuan (fail-closed bila tak dikenal), penulisan
/// atomik (`*.part` → rename), dan file tujuan yang sudah ada tidak pernah
/// ditimpa.
class ZipArchiveTool implements Tool {
  ZipArchiveTool({required this.workspaceRoot});

  final String workspaceRoot;

  static const maxEntries = 500;
  static const maxPerEntryBytes = 16 * 1024 * 1024;
  static const maxTotalBytes = 64 * 1024 * 1024;
  static const listingCount = 50;

  static const multiFileFormats = <String, String>{
    '.zip': 'zip',
    '.tar': 'tar',
    '.tar.gz': 'tar+gzip',
    '.tgz': 'tar+gzip',
    '.tar.bz2': 'tar+bzip2',
    '.tbz2': 'tar+bzip2',
    '.tbz': 'tar+bzip2',
    '.tar.xz': 'tar+xz',
    '.txz': 'tar+xz',
  };

  static const singleFileFormats = <String, String>{
    '.gz': 'gzip',
    '.bz2': 'bzip2',
    '.xz': 'xz',
    '.lzma': 'lzma',
  };

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'zip_archive',
    description:
        'Buat arsip/kompresi dari file atau folder di workspace. '
        'Format dari ekstensi tujuan: .zip, .tar, .tar.gz/.tgz, '
        '.tar.bz2/.tbz2, .tar.xz/.txz, atau kompresi single-file '
        '.gz/.bz2/.xz/.lzma (sumber wajib file). Pure Dart, tanpa '
        'biner eksternal. (.7z/.rar/.zst memakai archive_external.)',
    inputSchema: {
      'type': 'object',
      'properties': {
        'source': {
          'type': 'string',
          'description':
              'File atau folder sumber relatif workspace (folder '
              'diambil rekursif).',
        },
        'dest': {
          'type': 'string',
          'description':
              'Path arsip tujuan relatif workspace; format mengikuti '
              'ekstensi (default: <source> + .zip / .gz untuk file '
              'tunggal).',
        },
      },
      'required': ['source'],
    },
    risk: 'medium',
    timeoutSec: 300,
    maxOutputChars: 4000,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final srcRel = (args['source'] as String?)?.trim() ?? '';
    if (srcRel.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'error: source wajib',
        isError: true,
      );
    }
    final srcResolved = PathSafety.resolveInRoot(workspaceRoot, srcRel);
    if (srcResolved == null) {
      return ToolResult(
        callId: '',
        content: 'error: source di luar workspace atau tidak valid: $srcRel',
        isError: true,
      );
    }
    final src =
        FileSystemEntity.typeSync(srcResolved) == FileSystemEntityType.directory
        ? Directory(srcResolved)
        : File(srcResolved);
    if (!src.existsSync()) {
      return ToolResult(
        callId: '',
        content: 'error: source tidak ditemukan: $srcRel',
        isError: true,
      );
    }

    final destRel = (args['dest'] as String?)?.trim() ?? '';
    final isDirSource = src is Directory;
    final defaultExt = isDirSource ? '.zip' : '.gz';
    final destPath = destRel.isEmpty
        ? '$srcResolved$defaultExt'
        : p.join(p.dirname(srcResolved), destRel);
    final destResolved = PathSafety.resolveInRoot(workspaceRoot, destPath);
    if (destResolved == null) {
      return ToolResult(
        callId: '',
        content: 'error: dest di luar workspace atau tidak valid: $destRel',
        isError: true,
      );
    }
    final destLower = destResolved.toLowerCase();
    final format = _multiFormatOf(destLower);
    final singleFormat = format == null ? _singleFormatOf(destLower) : null;
    if (format == null && singleFormat == null) {
      return ToolResult(
        callId: '',
        content:
            'error: format tujuan tidak dikenal: ${p.basename(destResolved)} '
            '(didukung: .zip, .tar, .tar.gz/.tgz, .tar.bz2/.tbz2, '
            '.tar.xz/.txz, .gz, .bz2, .xz, .lzma; '
            'untuk .7z/.rar/.zst gunakan tool archive_external)',
        isError: true,
      );
    }
    if (singleFormat != null && isDirSource) {
      return const ToolResult(
        callId: '',
        content:
            'error: format single-file (.gz/.bz2/.xz/.lzma) hanya menerima '
            'sumber satu file — pakai format tar untuk folder',
        isError: true,
      );
    }

    final destFile = File(destResolved);
    if (destFile.existsSync()) {
      return const ToolResult(
        callId: '',
        content:
            'error: file tujuan sudah ada (fail-closed, hapus dulu '
            'bila ingin menimpa)',
        isError: true,
      );
    }

    try {
      final List<int> encoded;
      var entriesAdded = 0;
      if (singleFormat != null) {
        final bytes = (src as File).readAsBytesSync();
        if (bytes.length > maxPerEntryBytes) {
          return ToolResult(
            callId: '',
            content:
                'error: file sumber ${bytes.length} byte melebihi batas '
                '$maxPerEntryBytes',
            isError: true,
          );
        }
        encoded = _encodeSingle(singleFormat, bytes);
      } else {
        final files = _collectFiles(src as Directory);
        var total = 0;
        for (final f in files) {
          final size = f.lengthSync();
          if (size > maxPerEntryBytes) {
            return ToolResult(
              callId: '',
              content:
                  'error: file ${_displayRel(workspaceRoot, f.path)} '
                  '($size byte) melebihi batas $maxPerEntryBytes per entry',
              isError: true,
            );
          }
          total += size;
          if (total > maxTotalBytes) {
            return ToolResult(
              callId: '',
              content:
                  'error: total isi sumber $total byte melebihi batas '
                  '$maxTotalBytes (anti-bomb)',
              isError: true,
            );
          }
        }
        if (files.isEmpty) {
          return const ToolResult(
            callId: '',
            content: 'error: folder sumber tidak berisi file',
            isError: true,
          );
        }
        if (files.length > maxEntries) {
          return ToolResult(
            callId: '',
            content:
                'error: ${files.length} file melebihi batas '
                '$maxEntries entry (anti-bomb)',
            isError: true,
          );
        }
        encoded = _encodeMulti(format!, srcResolved, files);
        entriesAdded = files.length;
      }
      await destFile.parent.create(recursive: true);
      final tmp = File('$destResolved.${Random.secure().nextInt(1 << 32)}.part');
      tmp.createSync(exclusive: true);
      await tmp.writeAsBytes(encoded, flush: true);
      await tmp.rename(destResolved);
      final sizeNote = encoded.length;
      return ToolResult(
        callId: '',
        content: singleFormat != null
            ? 'kompresi sukses: ${_displayRel(workspaceRoot, srcResolved)} → '
                  '${_displayRel(workspaceRoot, destResolved)} '
                  '($singleFormat, $sizeNote byte)'
            : 'arsip sukses: $entriesAdded file → '
                  '${_displayRel(workspaceRoot, destResolved)} '
                  '($format, $sizeNote byte)',
      );
    } on ArchiveException catch (e) {
      return ToolResult(
        callId: '',
        content: 'error: gagal membuat arsip: $e',
        isError: true,
      );
    } on FileSystemException catch (e) {
      return ToolResult(
        callId: '',
        content: 'error: gagal membaca sumber: ${e.message}',
        isError: true,
      );
    }
  }

  List<int> _encodeSingle(String format, List<int> bytes) {
    switch (format) {
      case 'gzip':
        return const GZipEncoder().encode(bytes);
      case 'bzip2':
        return BZip2Encoder().encode(bytes);
      case 'xz':
        return XZEncoder().encode(bytes);
      case 'lzma':
        return lzma_codec.lzma.encode(bytes);
    }
    throw StateError('format single-file tidak dikenal: $format');
  }

  List<int> _encodeMulti(String format, String root, List<File> files) {
    if (format == 'zip') {
      final archive = Archive();
      for (final f in files) {
        final name = _entryName(root, f.path);
        archive.addFile(ArchiveFile(name, f.lengthSync(), f.readAsBytesSync()));
      }
      return ZipEncoder().encode(archive);
    }
    final tarBytes = _encodeTar(root, files);
    switch (format) {
      case 'tar':
        return tarBytes;
      case 'tar+gzip':
        return const GZipEncoder().encode(tarBytes);
      case 'tar+bzip2':
        return BZip2Encoder().encode(tarBytes);
      case 'tar+xz':
        return XZEncoder().encode(tarBytes);
    }
    throw StateError('format arsip tidak dikenal: $format');
  }

  List<int> _encodeTar(String root, List<File> files) {
    final archive = Archive();
    for (final f in files) {
      final name = _entryName(root, f.path);
      archive.addFile(ArchiveFile(name, f.lengthSync(), f.readAsBytesSync()));
    }
    return TarEncoder().encode(archive);
  }

  static String? _multiFormatOf(String destLower) {
    for (final entry in multiFileFormats.entries) {
      if (destLower.endsWith(entry.key)) return entry.value;
    }
    return null;
  }

  static String? _singleFormatOf(String destLower) {
    for (final entry in singleFileFormats.entries) {
      if (destLower.endsWith(entry.key)) return entry.value;
    }
    return null;
  }

  String _entryName(String root, String filePath) {
    final rel = _displayRel(root, filePath);
    return rel.replaceAll(r'\', '/');
  }

  List<File> _collectFiles(Directory dir) {
    final out = <File>[];
    final stack = <Directory>[dir];
    while (stack.isNotEmpty) {
      final current = stack.removeLast();
      for (final entity in current.listSync(followLinks: false)) {
        if (entity is Link) continue;
        if (entity is Directory) {
          stack.add(entity);
        } else if (entity is File) {
          out.add(entity);
        }
      }
    }
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  }
}

String _displayRel(String root, String absolute) {
  if (absolute.startsWith('$root/')) {
    return absolute.substring(root.length + 1);
  }
  return absolute;
}
