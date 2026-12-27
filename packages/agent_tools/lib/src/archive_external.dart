import 'dart:async';
import 'dart:convert';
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

/// Jalankan biner arsip; proses dimatikan saat tenggat atau kuota terlampaui.
Future<ProcessResult> runArchiveProcess(
  String executable,
  List<String> args, {
  required Duration timeout,
  String? watchDir,
  int maxBytes = 256 * 1024 * 1024,
}) async {
  final process = await Process.start(executable, args);
  await process.stdin.close();
  final out = <int>[];
  final err = <int>[];
  void collect(List<int> into, List<int> chunk) {
    if (into.length < 64 * 1024) into.addAll(chunk);
  }

  final subs = [
    process.stdout.listen((chunk) => collect(out, chunk)),
    process.stderr.listen((chunk) => collect(err, chunk)),
  ];
  final drained = Future.wait([for (final s in subs) s.asFuture<void>()]);
  int? code;
  final exit = process.exitCode.then((c) => code = c);
  final watch = Stopwatch()..start();

  bool overQuota() {
    if (watchDir == null) return false;
    var total = 0;
    try {
      for (final e in Directory(watchDir)
          .listSync(recursive: true, followLinks: false)) {
        if (e is File) total += e.lengthSync();
      }
    } on FileSystemException {
      return false; // file sedang dipindah; dicek lagi di putaran berikut
    }
    return total > maxBytes;
  }

  Future<Never> abort(Exception reason) async {
    process.kill(ProcessSignal.sigkill);
    for (final s in subs) {
      await s.cancel();
    }
    throw reason;
  }

  while (code == null) {
    if (watch.elapsed >= timeout) await abort(TimeoutException('timeout'));
    if (overQuota()) {
      await abort(const FileSystemException('hasil ekstraksi melebihi kuota'));
    }
    await Future.any<void>([
      exit,
      Future<void>.delayed(const Duration(milliseconds: 200)),
    ]);
  }
  await drained.timeout(const Duration(seconds: 2), onTimeout: () => <void>[]);
  if (overQuota()) {
    throw const FileSystemException('hasil ekstraksi melebihi kuota');
  }
  return ProcessResult(
    process.pid,
    code!,
    utf8.decode(out, allowMalformed: true),
    utf8.decode(err, allowMalformed: true),
  );
}

/// Pindahkan hasil staging ke [dest]. Mengembalikan alasan penolakan atau null.
String? promoteStaging(String source, String dest) {
  bool linked(String path) => FileSystemEntity.isLinkSync(path);
  final type = FileSystemEntity.typeSync(source, followLinks: false);
  if (type == FileSystemEntityType.file) {
    if (linked(dest)) return 'tujuan adalah symlink';
    File(source).renameSync(dest);
    return null;
  }
  if (type != FileSystemEntityType.directory) return 'tidak ada hasil ekstraksi';
  final entries =
      Directory(source).listSync(recursive: true, followLinks: false);
  if (entries.any((e) => e is Link)) return 'arsip berisi symlink';
  if (linked(dest)) return 'tujuan adalah symlink';
  Directory(dest).createSync(recursive: true);
  for (final entry in entries) {
    var current = dest;
    for (final part in p.split(p.relative(entry.path, from: source))) {
      current = p.join(current, part);
      if (linked(current)) return 'tujuan melewati symlink';
    }
    if (entry is Directory) {
      Directory(current).createSync(recursive: true);
    } else if (entry is File) {
      Directory(p.dirname(current)).createSync(recursive: true);
      entry.renameSync(current);
    }
  }
  return null;
}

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

    // Ekstraksi ditampung di staging berkuota sebelum dipindah ke tujuan.
    Directory? staging;
    var target = destResolved;
    if (operation == 'extract' && _runner == null) {
      final parent = Directory(p.dirname(destResolved!))
        ..createSync(recursive: true);
      staging = parent.createTempSync('.extract-');
      target = p.join(staging.path, 'out');
      if (format != 'zst') Directory(target).createSync();
    }

    final argv = _buildArgv(
      binary: binary,
      format: format,
      operation: operation,
      archivePath: resolved,
      dest: target,
    );

    try {
    ProcessResult result;
    try {
      if (_runner != null) {
        result = await _runner(argv.$1, argv.$2);
      } else {
        result = await runArchiveProcess(
          argv.$1,
          argv.$2,
          timeout: timeout,
          watchDir: staging?.path,
        );
      }
    } on TimeoutException {
      return ToolResult(
        callId: '',
        content: 'error: $binary timeout setelah ${timeout.inSeconds}s',
        isError: true,
      );
    } on FileSystemException catch (e) {
      return ToolResult(
        callId: '',
        content: 'error: $binary dihentikan: ${e.message}',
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
    if (staging != null) {
      final problem =
          promoteStaging(p.join(staging.path, 'out'), destResolved!);
      if (problem != null) {
        return ToolResult(
          callId: '',
          content: 'error: $problem',
          isError: true,
        );
      }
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
    } finally {
      if (staging != null && staging.existsSync()) {
        staging.deleteSync(recursive: true);
      }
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
