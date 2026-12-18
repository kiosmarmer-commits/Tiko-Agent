import 'dart:async';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;

import 'path_safety.dart';

/// `archive_external` — format arsip yang tidak punya codec pure-Dart
/// (.7z, .rar, .zst) dijalankan lewat biner host (`7z`/`7zz`/`7za`,
/// `unrar`/`rar`, `zstd`).
///
/// Fail-closed by design:
/// - Biner diprobe via `which` dari daftar nama tetap per format — tidak
///   ada jalur biner dari argumen model.
/// - Bila biner tidak ada, tool menolak dengan pesan jujur dan menyarankan
///   alternatif pure-Dart (`zip_archive`/`unzip_archive` untuk format lain).
/// - Semua path (arsip, dest) dijail workspace (PathSafety); opsi argv
///   tetap per format (tanpa interpolasi bebas); timeout per proses;
///   output biner terpotong.
///
/// Matriks operasi:
/// - .7z  : list / extract / create  (7z, 7zz, atau 7za)
/// - .rar : list / extract (unrar); create hanya bila biner `rar` ada
/// - .zst : compress / decompress single-file (zstd)
typedef ArchiveProcessRunner =
    Future<ProcessResult> Function(String executable, List<String> args);

typedef ArchiveBinaryProbe = Future<bool> Function(String binary);

class ArchiveExternalTool implements Tool {
  const ArchiveExternalTool({
    this.timeout = const Duration(seconds: 300),
    ArchiveProcessRunner? runner,
    ArchiveBinaryProbe? probe,
  }) : _runner = runner,
       _probe = probe;

  final Duration timeout;
  final ArchiveProcessRunner? _runner;
  final ArchiveBinaryProbe? _probe;

  static const _candidates = <String, List<String>>{
    '7z': ['7z', '7zz', '7za'],
    'rar': ['unrar', 'rar', '7z', '7zz', '7za'],
    'zst': ['zstd'],
  };

  static const _createCandidates = <String, List<String>>{
    '7z': ['7z', '7zz', '7za'],
    'rar': ['rar'],
    'zst': ['zstd'],
  };

  @override
  ToolSpec get spec => const ToolSpec(
    name: 'archive_external',
    description:
        'Operasi arsip format yang tidak didukung pure-Dart: .7z, .rar, '
        '.zst — memakai biner host (7z/unrar/rar/zstd) yang harus sudah '
        'terpasang. operation: list | extract | create. Fail-closed: '
        'tool menolak bila biner tidak tersedia. Path dijail workspace.',
    inputSchema: {
      'type': 'object',
      'properties': {
        'operation': {
          'type': 'string',
          'enum': ['list', 'extract', 'create'],
        },
        'format': {
          'type': 'string',
          'enum': ['7z', 'rar', 'zst'],
          'description':
              'Format arsip. .zst hanya single-file '
              'compress/decompress.',
        },
        'path': {
          'type': 'string',
          'description':
              'Path arsip relatif workspace (create: file/folder sumber; '
              'zst compress: file sumber).',
        },
        'dest': {
          'type': 'string',
          'description':
              'Tujuan relatif workspace: folder hasil extract, path '
              'arsip untuk create, atau file hasil decompress zst.',
        },
      },
      'required': ['operation', 'format', 'path'],
    },
    risk: 'high',
    timeoutSec: 300,
    maxOutputChars: 4000,
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final operation = ((args['operation'] as String?) ?? '').trim();
    if (operation != 'list' &&
        operation != 'extract' &&
        operation != 'create') {
      return const ToolResult(
        callId: '',
        content: 'error: operation harus list, extract, atau create',
        isError: true,
      );
    }
    final format = ((args['format'] as String?) ?? '').trim();
    if (!_candidates.containsKey(format)) {
      return ToolResult(
        callId: '',
        content:
            'error: format harus salah satu dari '
            '${_candidates.keys.join(", ")}',
        isError: true,
      );
    }
    final rel = ((args['path'] as String?) ?? '').trim();
    if (rel.isEmpty) {
      return const ToolResult(
        callId: '',
        content: 'error: path wajib',
        isError: true,
      );
    }
    final resolved = PathSafety.resolveInRoot(ctx.workspacePath, rel);
    if (resolved == null) {
      return ToolResult(
        callId: '',
        content: 'error: path di luar workspace atau tidak valid: $rel',
        isError: true,
      );
    }
    if (!File(resolved).existsSync() && !Directory(resolved).existsSync()) {
      return ToolResult(
        callId: '',
        content: 'error: path tidak ditemukan: $rel',
        isError: true,
      );
    }

    if (format == 'zst' && operation != 'create' && operation != 'extract') {
      return const ToolResult(
        callId: '',
        content:
            'error: .zst hanya mendukung create (compress) dan extract '
            '(decompress) single-file',
        isError: true,
      );
    }
    final isDirectory =
        FileSystemEntity.typeSync(resolved) == FileSystemEntityType.directory;
    if (operation == 'create' && format == 'zst' && isDirectory) {
      return const ToolResult(
        callId: '',
        content: 'error: .zst single-file — sumber create harus file',
        isError: true,
      );
    }

    final destRel = ((args['dest'] as String?) ?? '').trim();
    String? destResolved;
    if (operation != 'list') {
      if (destRel.isEmpty) {
        return ToolResult(
          callId: '',
          content: 'error: dest wajib untuk operation $operation',
          isError: true,
        );
      }
      final destPath = operation == 'extract'
          ? p.join(p.dirname(resolved), destRel)
          : p.join(p.dirname(resolved), destRel);
      destResolved = PathSafety.resolveInRoot(ctx.workspacePath, destPath);
      if (destResolved == null) {
        return ToolResult(
          callId: '',
          content: 'error: dest di luar workspace atau tidak valid: $destRel',
          isError: true,
        );
      }
    }

    final candidates = operation == 'create'
        ? _createCandidates[format]!
        : _candidates[format]!;
    final binary = await _findBinary(candidates);
    if (binary == null) {
      final alt = format == '7z'
          ? 'Gunakan zip_archive/unzip_archive untuk .zip/.tar/.gz/.bz2/.xz/'
                '.lzma (pure Dart).'
          : 'Pasang biner (mis. p7zip-full untuk .7z, unrar-free untuk .rar, '
                'zstd untuk .zst) atau konversi ke format pure-Dart.';
      return ToolResult(
        callId: '',
        content:
            'error: tidak ada biner untuk format .$format di host ini '
            '(dicoba: ${candidates.join(", ")}) — fail-closed. $alt',
        isError: true,
      );
    }

    final argv = _buildArgv(
      binary: binary,
      format: format,
      operation: operation,
      archivePath: resolved,
      dest: destResolved,
    );

    ProcessResult result;
    try {
      if (_runner != null) {
        result = await _runner(argv.$1, argv.$2);
      } else {
        result = await Process.run(argv.$1, argv.$2).timeout(timeout);
      }
    } on TimeoutException {
      return ToolResult(
        callId: '',
        content: 'error: $binary timeout setelah ${timeout.inSeconds}s',
        isError: true,
      );
    } on ProcessException catch (e) {
      return ToolResult(
        callId: '',
        content: 'error: gagal menjalankan $binary: ${e.message}',
        isError: true,
      );
    }

    if (result.exitCode != 0) {
      final err = '${result.stderr}'.trim();
      final out = '${result.stdout}'.trim();
      final detail = err.isNotEmpty ? err : out;
      return ToolResult(
        callId: '',
        content:
            'error: $binary keluar dengan kode ${result.exitCode}'
            '${detail.isEmpty ? '' : ': ${_clip(detail)}'}',
        isError: true,
      );
    }
    final out = '${result.stdout}'.trim();
    switch (operation) {
      case 'list':
        return ToolResult(
          callId: '',
          content: out.isEmpty ? 'arsip kosong atau tanpa listing' : _clip(out),
        );
      case 'extract':
        return ToolResult(
          callId: '',
          content: 'extract sukses: $rel → $destRel',
        );
      default:
        return ToolResult(
          callId: '',
          content: 'create sukses: $rel → $destRel',
        );
    }
  }

  Future<String?> _findBinary(List<String> candidates) async {
    final probe = _probe;
    for (final candidate in candidates) {
      final ok = probe != null
          ? await probe(candidate)
          : await _which(candidate);
      if (ok) return candidate;
    }
    return null;
  }

  Future<bool> _which(String binary) async {
    try {
      final r = await Process.run('which', [binary]);
      return r.exitCode == 0;
    } on Object {
      // best-effort — `which` gagal berarti biner dianggap tidak ada
      return false;
    }
  }

  /// Argv tetap per format/biner — tanpa interpolasi bebas dari model.
  (String, List<String>) _buildArgv({
    required String binary,
    required String format,
    required String operation,
    required String archivePath,
    required String? dest,
  }) {
    final isSevenZip = binary == '7z' || binary == '7zz' || binary == '7za';
    if (isSevenZip) {
      switch (operation) {
        case 'list':
          return (binary, ['l', '-ba', archivePath]);
        case 'extract':
          return (binary, ['x', '-y', '-o$dest', archivePath]);
        default:
          return (binary, ['a', '-y', dest!, archivePath]);
      }
    }
    if (binary == 'unrar' || binary == 'rar') {
      switch (operation) {
        case 'list':
          return (binary, ['l', archivePath]);
        default:
          return (binary, ['x', '-y', archivePath, '$dest/']);
      }
    }
    // zstd: single-file compress (create) / decompress (extract).
    return (
      binary,
      operation == 'create'
          ? ['-f', archivePath, '-o', dest!]
          : ['-d', '-f', archivePath, '-o', dest!],
    );
  }

  static String _clip(String s) =>
      s.length > 3000 ? '${s.substring(0, 3000)}…' : s;
}
