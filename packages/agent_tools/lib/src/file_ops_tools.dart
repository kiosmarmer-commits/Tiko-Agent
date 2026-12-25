import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';
import 'package:path/path.dart' as p;

import 'path_safety.dart';
import 'file_safety.dart';
import 'file_io.dart';

Future<void> _renameEntity(String source, String destination) async {
  final type = await FileSystemEntity.type(source, followLinks: false);
  switch (type) {
    case FileSystemEntityType.directory:
      await Directory(source).rename(destination);
    case FileSystemEntityType.file:
      await File(source).rename(destination);
    case FileSystemEntityType.link:
      await Link(source).rename(destination);
    default:
      throw FileSystemException('Jenis entity tidak didukung', source);
  }
}

/// Alat operasi file tambahan (paritas tool file management): `file_info`,
/// `move_copy`, `diff_files`, `delete_file` (soft-delete ke trash), dan
/// `file_watcher`. Semua path dijail ke workspace via PathSafety
/// (symlink-aware, fail-closed), semua ukuran output dibatasi.

/// `file_info` — metadata file/dir: ukuran, tipe, mtime, jumlah baris,
/// sha256 (untuk file teks kecil). Read-only.
class FileInfoTool implements Tool {
  FileInfoTool({required this.workspaceRoot, this.maxHashBytes = 8 * 1024 * 1024});

  final String workspaceRoot;
  final int maxHashBytes;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'file_info',
        description:
            'Metadata file/folder: tipe, ukuran, mtime, jumlah baris, '
            'sha256 (file kecil). Read-only.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'path': {
              'type': 'string',
              'description': 'Path relatif workspace (wajib).',
            },
          },
          'required': ['path'],
        },
        risk: 'low',
        parallelSafe: true,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final rel = ((args['path'] as String?) ?? '').trim();
    if (rel.isEmpty) {
      return const ToolResult(
          callId: '', content: 'error: path wajib', isError: true);
    }
    final resolved = PathSafety.resolveInRoot(workspaceRoot, rel);
    if (resolved == null) {
      return ToolResult(
          callId: '', content: 'error: path di luar workspace: $rel', isError: true);
    }
    final readBlock = readBlockError(rel);
    if (readBlock != null || isRuntimeStatePath(rel)) {
      return ToolResult(
        callId: '',
        content: readBlock ?? 'Read denied: state runtime .tiko/ diblokir',
        isError: true,
      );
    }
    final type = await FileSystemEntity.type(resolved, followLinks: true);
    if (type == FileSystemEntityType.notFound) {
      return ToolResult(
          callId: '', content: 'error: tidak ditemukan: $rel', isError: true);
    }
    final isDir = type == FileSystemEntityType.directory;
    final info = isDir ? await Directory(resolved).stat() : await File(resolved).stat();
    final buf = StringBuffer()
      ..writeln('path: $rel')
      ..writeln('type: ${isDir ? 'directory' : 'file'}')
      ..writeln('size_bytes: ${info.size}')
      ..writeln('modified: ${info.modified.toIso8601String()}');
    if (!isDir) {
      const maxLineCountBytes = 2 * 1024 * 1024;
      if (info.size > maxLineCountBytes) {
        buf.writeln('lines: (dilewati, file > $maxLineCountBytes bytes)');
      } else {
        int? lineCount;
        try {
          lineCount = await FileTextIO.countLines(File(resolved));
        } on FileSystemException {
          lineCount = null;
        } on FormatException {
          lineCount = null;
        }
        if (lineCount != null) {
          buf.writeln('lines: $lineCount');
        } else {
          buf.writeln('lines: (tidak dapat dihitung)');
        }
      }
      if (info.size <= maxHashBytes) {
        try {
          buf.writeln('sha256: ${await FileTextIO.hashFile(File(resolved))}');
        } on FileSystemException {
          buf.writeln('sha256: (tidak dapat dibaca)');
        }
      } else {
        buf.writeln('sha256: (dilewati, file > $maxHashBytes bytes)');
      }
    }
    return ToolResult(callId: '', content: buf.toString().trim());
  }
}

/// `move_copy` — pindah atau salin file/folder di dalam workspace.
/// Refuse menimpa tujuan yang sudah ada kecuali overwrite=true.
class MoveCopyTool implements Tool {
  MoveCopyTool({required this.workspaceRoot});

  final String workspaceRoot;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'move_copy',
        description:
            'Pindah (move) atau salin (copy) file/folder di dalam workspace. '
            'Tujuan yang sudah ada ditolak kecuali overwrite=true.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'src': {'type': 'string', 'description': 'Path sumber relatif workspace.'},
            'dest': {'type': 'string', 'description': 'Path tujuan relatif workspace.'},
            'mode': {
              'type': 'string',
              'enum': ['move', 'copy'],
              'description': 'Default move.',
            },
            'overwrite': {'type': 'boolean', 'description': 'Default false.'},
          },
          'required': ['src', 'dest'],
        },
        risk: 'medium',
        timeoutSec: 120,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final srcRel = ((args['src'] as String?) ?? '').trim();
    final destRel = ((args['dest'] as String?) ?? '').trim();
    if (srcRel.isEmpty || destRel.isEmpty) {
      return const ToolResult(
          callId: '', content: 'error: src dan dest wajib', isError: true);
    }
    final src = PathSafety.resolveInRoot(workspaceRoot, srcRel);
    final dest = PathSafety.resolveInRoot(workspaceRoot, destRel);
    if (src == null || dest == null) {
      return const ToolResult(
          callId: '', content: 'error: src/dest di luar workspace', isError: true);
    }
    final srcReadBlock = readBlockError(srcRel);
    final srcWriteDenial = writeDenial(srcRel);
    final destWriteDenial = writeDenial(destRel);
    if (srcReadBlock != null ||
        srcWriteDenial != null ||
        destWriteDenial != null ||
        isRuntimeStatePath(srcRel) ||
        isRuntimeStatePath(destRel)) {
      return ToolResult(
        callId: '',
        content:
            srcReadBlock ??
            srcWriteDenial ??
            destWriteDenial ??
            'File operation denied: path sensitif atau state runtime .tiko/',
        isError: true,
      );
    }
    if (await FileSystemEntity.type(src, followLinks: true) ==
        FileSystemEntityType.notFound) {
      return ToolResult(
          callId: '', content: 'error: sumber tidak ditemukan: $srcRel', isError: true);
    }
    if (p.equals(src, dest)) {
      return const ToolResult(
          callId: '', content: 'error: src == dest', isError: true);
    }
    final overwrite = args['overwrite'] == true;
    if (await FileSystemEntity.type(dest, followLinks: true) != FileSystemEntityType.notFound && !overwrite) {
      return ToolResult(
        callId: '',
        content: 'error: tujuan sudah ada: $destRel (set overwrite=true untuk menimpa)',
        isError: true,
      );
    }
    final isMove = (args['mode'] as String?) != 'copy';
    try {
      await Directory(p.dirname(dest)).create(recursive: true);
      var skipped = 0;
      if (isMove) {
        await _move(src, dest);
      } else {
        skipped = await _copy(src, dest);
      }
      final note = skipped > 0 ? ' ($skipped symlink/file khusus dilewati)' : '';
      return ToolResult(
          callId: '',
          content: '${isMove ? 'moved' : 'copied'} $srcRel -> $destRel$note');
    } on FileSystemException catch (e) {
      return ToolResult(
          callId: '', content: 'error: ${e.message}', isError: true);
    }
  }

  Future<void> _move(String src, String dest) async {
    if (FileSystemEntity.isDirectorySync(src) &&
        p.isWithin(src, dest) &&
        !p.equals(src, dest)) {
      throw const FileSystemException(
          'tujuan berada di dalam sumber (move dir ke dalam dirinya)');
    }
    await _renameEntity(src, dest);
  }

  /// Salin tanpa mengikuti symlink; symlink dan file khusus dilewati.
  /// Mengembalikan jumlah entri yang dilewati.
  Future<int> _copy(String src, String dest) async {
    final type = await FileSystemEntity.type(src, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      await Directory(dest).create(recursive: true);
      var skipped = 0;
      await for (final e in Directory(src).list(followLinks: false)) {
        skipped += await _copy(e.path, p.join(dest, p.basename(e.path)));
      }
      return skipped;
    }
    if (type == FileSystemEntityType.file) {
      await File(src).copy(dest);
      return 0;
    }
    return type == FileSystemEntityType.notFound ? 0 : 1;
  }
}

/// `diff_files` — unified diff dua file di workspace (non-git), via LCS
/// per baris. Batas: 2 MB per file, 20.000 baris per file.
class DiffFilesTool implements Tool {
  DiffFilesTool({required this.workspaceRoot, this.maxLines = 20000});

  final String workspaceRoot;
  final int maxLines;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'diff_files',
        description:
            'Unified diff dua file di workspace (tanpa git). Default 3 baris '
            'konteks.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'a': {'type': 'string', 'description': 'Path file lama.'},
            'b': {'type': 'string', 'description': 'Path file baru.'},
            'context': {
              'type': 'integer',
              'description': 'Baris konteks (default 3, maks 10).',
            },
          },
          'required': ['a', 'b'],
        },
        risk: 'low',
        parallelSafe: true,
        maxOutputChars: 30000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final aRel = ((args['a'] as String?) ?? '').trim();
    final bRel = ((args['b'] as String?) ?? '').trim();
    if (aRel.isEmpty || bRel.isEmpty) {
      return const ToolResult(
          callId: '', content: 'error: a dan b wajib', isError: true);
    }
    final aPath = PathSafety.resolveInRoot(workspaceRoot, aRel);
    final bPath = PathSafety.resolveInRoot(workspaceRoot, bRel);
    if (aPath == null || bPath == null) {
      return const ToolResult(
          callId: '', content: 'error: a/b di luar workspace', isError: true);
    }
    for (final entry in {'a': aRel, 'b': bRel}.entries) {
      final readBlock = readBlockError(entry.value);
      if (readBlock != null || isRuntimeStatePath(entry.value)) {
        return ToolResult(
          callId: '',
          content: readBlock ?? 'Read denied: state runtime .tiko/ diblokir',
          isError: true,
        );
      }
    }
    for (final entry in {'a': aPath, 'b': bPath}.entries) {
      final file = File(entry.value);
      if (!await file.exists()) {
        return ToolResult(
            callId: '', content: 'error: file ${entry.key} tidak ada',
            isError: true);
      }
    }
    var contextLines = (args['context'] as num?)?.toInt() ?? 3;
    if (contextLines < 0) contextLines = 0;
    if (contextLines > 10) contextLines = 10;
    final aLines = await FileTextIO.readLinesBounded(
      File(aPath),
      maxLines: maxLines,
    );
    final bLines = await FileTextIO.readLinesBounded(
      File(bPath),
      maxLines: maxLines,
    );
    if (aLines == null ||
        bLines == null ||
        aLines.length * bLines.length > 4000000) {
      return _largeDiff(aRel, aPath, bRel, bPath);
    }
    final diff = _unifiedDiff(aLines, bLines, aRel, bRel, contextLines);
    return ToolResult(
        callId: '',
        content: diff.isEmpty ? '(identik)' : diff.join('\n'),
    );
  }

  Future<ToolResult> _largeDiff(
    String aRel,
    String aPath,
    String bRel,
    String bPath,
  ) async {
    final aPage = await FileTextIO.readLinePage(
      File(aPath),
      limit: 2000,
      exactTotal: false,
    );
    final bPage = await FileTextIO.readLinePage(
      File(bPath),
      limit: 2000,
      exactTotal: false,
    );
    final output = <String>[
      '--- a/$aRel',
      '+++ b/$bRel',
      '@@ diff streaming (bounded) @@',
    ];
    var foundDifference = false;
    final common = aPage.lines.length < bPage.lines.length
        ? aPage.lines.length
        : bPage.lines.length;
    for (var i = 0; i < common; i++) {
      if (aPage.lines[i] != bPage.lines[i]) {
        output
          ..add('-${aPage.lines[i]}')
          ..add('+${bPage.lines[i]}');
        foundDifference = true;
        break;
      }
    }
    if (!foundDifference &&
        aPage.totalKnown &&
        bPage.totalKnown &&
        aPage.totalLines != bPage.totalLines) {
      final index = common;
      if (index < aPage.lines.length) output.add('-${aPage.lines[index]}');
      if (index < bPage.lines.length) output.add('+${bPage.lines[index]}');
      foundDifference = true;
    }
    if (!foundDifference &&
        aPage.totalKnown &&
        bPage.totalKnown &&
        aPage.totalLines == aPage.lines.length &&
        bPage.totalLines == bPage.lines.length &&
        aPage.lines.length == bPage.lines.length) {
      var identical = true;
      for (var i = 0; i < aPage.lines.length; i++) {
        if (aPage.lines[i] != bPage.lines[i]) {
          identical = false;
          break;
        }
      }
      if (identical) return const ToolResult(callId: '', content: '(identik)');
    }
    if (!foundDifference) {
      output.add(
        '…[file besar: diff penuh dipotong; gunakan read_file dengan offset/limit]',
      );
    }
    final aTotal = aPage.totalKnown ? '${aPage.totalLines}' : '${aPage.totalLines}+';
    final bTotal = bPage.totalKnown ? '${bPage.totalLines}' : '${bPage.totalLines}+';
    output.add('…[total baris: a=$aTotal, b=$bTotal]');
    return ToolResult(callId: '', content: output.join('\n'));
  }

  /// LCS berbasis DP per baris. O(n*m) memori baris boolean — aman untuk
  /// batas 20k baris (bitset DP terkendali karena prefix/suffix umum
/// sudah dipotong sebelum DP).
  /// Untuk tetap terkendali, file > 5000 baris dipotong dulu ke nub
  /// perubahan via prefix/suffix umum (kasus umum edit terlokal).
  List<String> _unifiedDiff(
    List<String> a,
    List<String> b,
    String aRel,
    String bRel,
    int context,
  ) {
    var start = 0;
    while (start < a.length && start < b.length && a[start] == b[start]) {
      start++;
    }
    var endA = a.length;
    var endB = b.length;
    while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
      endA--;
      endB--;
    }
    final midA = a.sublist(start, endA);
    final midB = b.sublist(start, endB);
    final ops = _diffOps(midA, midB);
    if (ops.isEmpty) return const [];

    final out = <String>[
      '--- a/$aRel',
      '+++ b/$bRel',
    ];
    // Kelompokkan ops jadi hunk dengan konteks.
    final ctx = start > context ? context : start;
    var hunkA = start - ctx;
    var hunkB = start - ctx;
    final hunkLines = <String>[];
    void addCtx(int count) {
      for (var i = 0; i < count; i++) {
        hunkLines.add(' ${a[hunkA + i]}');
      }
      hunkA += count;
      hunkB += count;
    }

    if (start > 0) addCtx(ctx);
    final tailCtx = (a.length - endA) < context ? (a.length - endA) : context;
    for (final op in ops) {
      switch (op.$1) {
        case 0: // sama
          hunkLines.add(' ${op.$2}');
          hunkA++;
          hunkB++;
        case 1: // dihapus dari a
          hunkLines.add('-${op.$2}');
          hunkA++;
        default: // ditambah di b
          hunkLines.add('+${op.$2}');
          hunkB++;
      }
    }
    if (tailCtx > 0) addCtx(tailCtx);
    final lenA = hunkLines.where((l) => l.startsWith('-') || l.startsWith(' ')).length;
    final lenB = hunkLines.where((l) => l.startsWith('+') || l.startsWith(' ')).length;
    out.add('@@ -${(hunkA - lenA + 1).clamp(1, 1 << 31)},$lenA '
        '+${(hunkB - lenB + 1).clamp(1, 1 << 31)},$lenB @@');
    out.addAll(hunkLines);
    return out;
  }

  /// LCS DP sederhana: list pasangan (op, line): 0=sama, 1=hapus(a), 2=tambah(b).
  /// Hanya dipanggil untuk bagian tengah yang berubah (prefix/suffix umum
  /// sudah dipotong), jadi ukuran DP terkendali.
  List<(int, String)> _diffOps(List<String> a, List<String> b) {
    final n = a.length;
    final m = b.length;
    final dp = List.generate(n + 1, (_) => List.filled(m + 1, 0));
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        dp[i][j] = a[i] == b[j] ? dp[i + 1][j + 1] + 1 : _max(dp[i + 1][j], dp[i][j + 1]);
      }
    }
    final out = <(int, String)>[];
    var i = 0;
    var j = 0;
    while (i < n && j < m) {
      if (a[i] == b[j]) {
        out.add((0, a[i]));
        i++;
        j++;
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        out.add((1, a[i]));
        i++;
      } else {
        out.add((2, b[j]));
        j++;
      }
    }
    while (i < n) {
      out.add((1, a[i]));
      i++;
    }
    while (j < m) {
      out.add((2, b[j]));
      j++;
    }
    return out;
  }

  static int _max(int a, int b) => a >= b ? a : b;
}

/// `delete_file` — soft-delete: file/folder dipindah ke subfolder
/// `data/trash/` di dalam workspace, bukan dihapus permanen (fail-safe, bisa
/// dipulihkan manual). Dalam workspace agar PathSafety tetap berlaku.
class DeleteFileTool implements Tool {
  DeleteFileTool({required this.workspaceRoot, this.trashDirName = 'data/trash'});

  final String workspaceRoot;
  final String trashDirName;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'delete_file',
        description:
            'Soft-delete file/folder: dipindah ke data/trash/ workspace '
            '(bukan dihapus permanen). Risk high — melewati approval gate.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'path': {'type': 'string', 'description': 'Path relatif workspace.'},
          },
          'required': ['path'],
        },
        risk: 'high',
        timeoutSec: 60,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final rel = ((args['path'] as String?) ?? '').trim();
    if (rel.isEmpty) {
      return const ToolResult(
          callId: '', content: 'error: path wajib', isError: true);
    }
    if (rel == '.' || rel == './') {
      return const ToolResult(
          callId: '', content: 'menolak delete root workspace', isError: true);
    }
    final resolved = PathSafety.resolveInRoot(workspaceRoot, rel);
    if (resolved == null) {
      return ToolResult(
          callId: '', content: 'error: path di luar workspace: $rel', isError: true);
    }
    if (p.equals(resolved, p.normalize(workspaceRoot))) {
      return const ToolResult(
          callId: '', content: 'menolak delete root workspace', isError: true);
    }
    final denial = writeDenial(rel);
    if (denial != null || isRuntimeStatePath(rel)) {
      return ToolResult(
        callId: '',
        content: denial ?? 'Write denied: state runtime .tiko/ diblokir',
        isError: true,
      );
    }
    final entity = await FileSystemEntity.type(resolved, followLinks: true);
    if (entity == FileSystemEntityType.notFound) {
      return ToolResult(
          callId: '', content: 'error: tidak ditemukan: $rel', isError: true);
    }
    final trash = p.join(p.normalize(workspaceRoot), trashDirName);
    final normalizedResolved = p.normalize(resolved);
    final normalizedTrash = p.normalize(trash);
    if (normalizedResolved == normalizedTrash ||
        p.isWithin(normalizedResolved, normalizedTrash) ||
        p.isWithin(normalizedTrash, normalizedResolved)) {
      return const ToolResult(
        callId: '',
        content:
            'error: tidak dapat memindahkan folder ke dalam trash-nya sendiri',
        isError: true,
      );
    }
    try {
      await Directory(trash).create(recursive: true);
      final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-');
      final dest = p.join(trash, '$stamp-${p.basename(resolved)}');
      await _renameEntity(resolved, dest);
      return ToolResult(callId: '', content: 'dipindah ke trash: $dest');
    } on FileSystemException catch (e) {
      return ToolResult(callId: '', content: 'error: ${e.message}', isError: true);
    }
  }
}

/// `file_watcher` — pantau perubahan file/folder (aksi start/stop/status).
/// Event ditampung di memori (maks 200 entri, dibatasi lifetime tool) dan
/// dibaca via status. Watcher hanya hidup selama runtime proses ini.
class FileWatchTool implements Tool {
  FileWatchTool({required this.workspaceRoot, this.maxEvents = 200});

  final String workspaceRoot;
  final int maxEvents;

  final Map<String, _Watcher> _watchers = {};
  int _counter = 0;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'file_watcher',
        description:
            'Pantau perubahan file/folder di workspace. Aksi: start (mulai '
            'watch) | status (event terbuffer + daftar watcher) | stop.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['start', 'status', 'stop'],
              'description': 'Default status.',
            },
            'path': {
              'type': 'string',
              'description': 'Path relatif workspace (wajib untuk start/stop).',
            },
            'id': {
              'type': 'string',
              'description': 'ID watcher (untuk stop; default watcher terakhir).',
            },
          },
        },
        risk: 'low',
        timeoutSec: 15,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final action = ((args['action'] as String?) ?? 'status').trim();
    switch (action) {
      case 'start':
        return _start(args);
      case 'stop':
        return _stop(args);
      case 'status':
        return ToolResult(callId: '', content: _status());
      default:
        return ToolResult(
            callId: '', content: 'aksi tidak dikenal: $action', isError: true);
    }
  }

  ToolResult _start(Map<String, dynamic> args) {
    final rel = ((args['path'] as String?) ?? '').trim();
    if (rel.isEmpty) {
      return const ToolResult(
          callId: '', content: 'error: path wajib untuk action=start', isError: true);
    }
    final resolved = PathSafety.resolveInRoot(workspaceRoot, rel);
    if (resolved == null) {
      return ToolResult(
          callId: '', content: 'error: path di luar workspace: $rel', isError: true);
    }
    if (FileSystemEntity.typeSync(resolved, followLinks: true) == FileSystemEntityType.notFound) {
      return ToolResult(
          callId: '', content: 'error: tidak ditemukan: $rel', isError: true);
    }
    final dir = FileSystemEntity.isDirectorySync(resolved)
        ? Directory(resolved)
        : File(resolved).parent;
    _counter++;
    final id = 'watch-$_counter';
    try {
      final sub = dir.watch(events: FileSystemEvent.create | FileSystemEvent.modify | FileSystemEvent.delete | FileSystemEvent.move).listen(
        (event) {
          final w = _watchers[id];
          if (w == null) return;
          w.events.add(
            '${DateTime.now().toUtc().toIso8601String()} ${_eventName(event.type)} '
            '${p.relative(event.path, from: workspaceRoot)}',
          );
          if (w.events.length > maxEvents) w.events.removeAt(0);
        },
        onError: (Object e) {
          final w = _watchers[id];
          if (w == null) return;
          w.events.add('${DateTime.now().toUtc().toIso8601String()} error $e');
          if (w.events.length > maxEvents) w.events.removeAt(0);
        },
        cancelOnError: true,
      );
      _watchers[id] = _Watcher(subscription: sub, path: rel, events: []);
      return ToolResult(callId: '', content: 'watcher aktif: $id ($rel)');
    } on FileSystemException catch (e) {
      return ToolResult(callId: '', content: 'error: ${e.message}', isError: true);
    }
  }

  ToolResult _stop(Map<String, dynamic> args) {
    final id = ((args['id'] as String?) ?? '').trim();
    final target = id.isEmpty
        ? _watchers.keys.isEmpty ? null : _watchers.keys.last
        : id;
    if (target == null || !_watchers.containsKey(target)) {
      return ToolResult(
          callId: '', content: 'watcher tidak ditemukan: $target', isError: true);
    }
    _watchers.remove(target)!.subscription.cancel();
    return ToolResult(callId: '', content: 'watcher dihentikan: $target');
  }

  String _status() {
    if (_watchers.isEmpty) return '(tidak ada watcher aktif)';
    final buf = StringBuffer();
    for (final e in _watchers.entries) {
      buf.writeln('=== ${e.key} (${e.value.path}) ===');
      if (e.value.events.isEmpty) {
        buf.writeln('(belum ada event)');
      } else {
        buf.writeln(e.value.events.take(50).join('\n'));
        if (e.value.events.length > 50) {
          buf.writeln('… total ${e.value.events.length} event (menampilkan 50)');
        }
      }
    }
    return buf.toString().trim();
  }

  static String _eventName(int type) => switch (type) {
        FileSystemEvent.create => 'create',
        FileSystemEvent.delete => 'delete',
        FileSystemEvent.move => 'move',
        _ => 'modify',
      };
}

class _Watcher {
  _Watcher({required this.subscription, required this.path, required this.events});

  final StreamSubscription<FileSystemEvent> subscription;
  final String path;
  final List<String> events;
}

/// `data_parse` — parse teks JSON atau CSV (RFC4180-lite) jadi struktur
/// JSON terukur. Sumber: param `text` atau file relatif workspace.
class DataParseTool implements Tool {
  DataParseTool({required this.workspaceRoot, this.limitRows = 1000});

  final String workspaceRoot;
  final int limitRows;

  @override
  ToolSpec get spec => const ToolSpec(
        name: 'data_parse',
        description:
            'Parse JSON atau CSV (dari `text` atau file di workspace) jadi '
            'struktur JSON. CSV: baris pertama dianggap header.',
        inputSchema: {
          'type': 'object',
          'properties': {
            'text': {'type': 'string', 'description': 'Konten mentah (opsional).'},
            'path': {
              'type': 'string',
              'description': 'Path file relatif workspace (bila text kosong).',
            },
            'format': {
              'type': 'string',
              'enum': ['json', 'csv', 'auto'],
              'description': 'Default auto (deteksi dari konten).',
            },
          },
        },
        risk: 'low',
        parallelSafe: true,
        maxOutputChars: 30000,
      );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final textArg = (args['text'] as String?) ?? '';
    var text = textArg;
    if (text.trim().isEmpty) {
      final rel = ((args['path'] as String?) ?? '').trim();
      if (rel.isEmpty) {
        return const ToolResult(
            callId: '', content: 'error: isi text atau path', isError: true);
      }
      final resolved = PathSafety.resolveInRoot(workspaceRoot, rel);
      if (resolved == null) {
        return const ToolResult(
            callId: '', content: 'error: path di luar workspace', isError: true);
      }
      final readBlock = readBlockError(rel);
      if (readBlock != null || isRuntimeStatePath(rel)) {
        return ToolResult(
          callId: '',
          content: readBlock ?? 'Read denied: state runtime .tiko/ diblokir',
          isError: true,
        );
      }
      final f = File(resolved);
      if (!await f.exists()) {
        return ToolResult(
            callId: '', content: 'error: file tidak ditemukan: $rel', isError: true);
      }
      if (await f.length() > 2 * 1024 * 1024) {
        return const ToolResult(
            callId: '', content: 'error: file > 2 MB', isError: true);
      }
      text = await f.readAsString();
    }
    var format = ((args['format'] as String?) ?? 'auto').trim().toLowerCase();
    if (format == 'auto') {
      format = text.trimLeft().startsWith('{') || text.trimLeft().startsWith('[')
          ? 'json'
          : 'csv';
    }
    try {
      if (format == 'json') {
        final data = jsonDecode(text);
        return ToolResult(
          callId: '',
          content: jsonEncode({
            'format': 'json',
            'data': data,
          }),
        );
      }
      final rows = _parseCsv(text);
      if (rows.isEmpty) {
        return const ToolResult(callId: '', content: '(csv kosong)');
      }
      final header = rows.first;
      final limited = rows.length > limitRows ? rows.sublist(1, limitRows + 1) : rows.sublist(1);
      return ToolResult(
        callId: '',
        content: jsonEncode({
          'format': 'csv',
          'columns': header,
          'row_count': limited.length,
          'truncated': rows.length - 1 > limitRows,
          'data': [
            for (final r in limited)
              {for (var i = 0; i < header.length && i < r.length; i++) header[i]: r[i]},
          ],
        }),
      );
    } on FormatException catch (e) {
      return ToolResult(callId: '', content: 'error: parse gagal: ${e.message}', isError: true);
    }
  }

  /// Parser CSV sederhana: koma pemisah, kutip ganda escape (""),
  /// newline dalam kutip didukung. Null-tolerant terhadap baris rusak.
  static List<List<String>> _parseCsv(String input) {
    final rows = <List<String>>[];
    final field = StringBuffer();
    final row = <String>[];
    var inQuotes = false;
    for (var i = 0; i < input.length; i++) {
      final c = input[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(c);
        }
      } else if (c == '"') {
        inQuotes = true;
      } else if (c == ',') {
        row.add(field.toString());
        field.clear();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < input.length && input[i + 1] == '\n') i++;
        row.add(field.toString());
        field.clear();
        if (row.length > 1 || row.first.isNotEmpty) rows.add(List.of(row));
        row.clear();
      } else {
        field.write(c);
      }
    }
    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString());
      if (row.length > 1 || row.first.isNotEmpty) rows.add(row);
    }
    return rows;
  }
}
