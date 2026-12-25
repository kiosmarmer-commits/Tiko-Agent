// Hermes parity: `agent/checkpoints/` (manager.py, refs.py, undo_hint.py,
// pruning.py) — snapshot file workspace SEBELUM mutasi sehingga `/undo`
// bisa memulihkan keadaan pra-turn.
//
// Deviasi sadar dari Hermes (didokumentasikan): Hermes memakai shadow git
// store bersama lintas proses dengan retention penuh; Tiko memakai
// snapshot in-memory per sesi yang terikat batas ketat (per-file ≤
// `maxFileBytes`, per-batch ≤ `maxBatchFiles`, riwayat per sesi dibatasi
// host) — cukup untuk undo tingkat turn, tanpa menyimpan duplikat konten
// di luar umur proses.
//
// Fail-closed: path di luar jail workspace (absolut, `..`, escape root)
// tidak pernah di-snapshot; semua operasi never-raises.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Satu snapshot isi file SEBELUM mutasi (satu tool call mutatif).
class FileCheckpoint {
  const FileCheckpoint({
    required this.id,
    required this.relPath,
    required this.existed,
    this.content,
    required this.at,
    required this.reason,
    this.isDirectory = false,
    this.children = const [],
  });

  /// Id unik checkpoint (`cp-<epochMs>-<seq>`).
  final String id;

  /// Path relatif workspace (sudah tervalidasi jail).
  final String relPath;

  /// False = file belum ada saat snapshot → restore menghapus file.
  final bool existed;

  /// Isi pre-mutasi (null bila [existed] false).
  final String? content;
  final DateTime at;

  /// Nama tool yang memicu snapshot (write_file / patch_file).
  final String reason;
  final bool isDirectory;
  final List<FileCheckpoint> children;

  Map<String, dynamic> toJson() => {
        'id': id,
        'path': relPath,
        'existed': existed,
        if (content != null) 'content_base64': base64.encode(utf8.encode(content!)),
        'at': at.toIso8601String(),
        'reason': reason,
        if (isDirectory) 'directory': true,
        if (children.isNotEmpty)
          'children': children.map((child) => child.toJson()).toList(),
      };

  static FileCheckpoint? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final path = raw['path'];
    final reason = raw['reason'];
    final at = raw['at'];
    if (id is! String || path is! String || reason is! String) return null;
    final parsedAt = DateTime.tryParse(at is String ? at : '');
    if (parsedAt == null) return null;
    final existed = raw['existed'] == true;
    final isDirectory = raw['directory'] == true;
    final children = <FileCheckpoint>[];
    if (isDirectory && raw['children'] is List) {
      for (final entry in raw['children'] as List) {
        final child = fromJson(entry);
        if (child == null) return null;
        children.add(child);
      }
    }
    String? content;
    final b64 = raw['content_base64'];
    if (existed && b64 is String) {
      try {
        content = utf8.decode(base64.decode(b64));
      } catch (_) {
        return null;
      }
    }
    return FileCheckpoint(
      id: id,
      relPath: path,
      existed: existed,
      content: existed && !isDirectory ? content : null,
      at: parsedAt,
      reason: reason,
      isDirectory: isDirectory,
      children: children,
    );
  }
}

/// Store snapshot checkpoint + restore.
class CheckpointStore {
  CheckpointStore({
    this.maxFileBytes = 1 << 20,
    this.maxBatchFiles = 10,
  });

  /// File lebih besar dari ini tidak di-snapshot (snapshot bukan backup
  /// penuh workspace — Hermes juga membatasi ukuran).
  final int maxFileBytes;

  /// Maksimum file per batch tool (batch paralel bisa memuat banyak call).
  final int maxBatchFiles;

  int _seq = 0;

  String _nextId() {
    _seq += 1;
    return 'cp-${DateTime.now().microsecondsSinceEpoch}-$_seq';
  }

  /// Validasi jail dengan canonical root dan seluruh komponen yang ada.
  ///
  /// Symlink hanya diikuti secara eksplisit bila target kanonisnya tetap di
  /// dalam workspace. Path hasil berupa path kanonis agar I/O berikutnya tidak
  /// melewati alias symlink yang sudah diperiksa.
  /// Ini defense-in-depth, bukan perlindungan penuh terhadap race/TOCTOU.
  String? _resolveInside(String workspaceRoot, String relPath) {
    try {
      if (relPath.trim().isEmpty || p.isAbsolute(relPath)) return null;

      final workspace = Directory(workspaceRoot);
      if (!workspace.existsSync()) return null;
      final root = p.normalize(workspace.resolveSymbolicLinksSync());
      final lexical = p.normalize(p.join(root, relPath));
      if (lexical == root || !p.isWithin(root, lexical)) return null;

      final relative = p.relative(lexical, from: root);
      final parts = p.split(relative);
      var current = root;

      for (var index = 0; index < parts.length; index++) {
        final part = parts[index];
        if (part.isEmpty || part == '.') continue;

        final candidate = p.join(current, part);
        final type = FileSystemEntity.typeSync(candidate, followLinks: false);

        // Setelah komponen pertama yang belum ada, tidak ada komponen
        // turunannya yang bisa eksis. Normalisasi dan cek batas root lagi.
        if (type == FileSystemEntityType.notFound) {
          final remaining = parts.skip(index).join(p.separator);
          final unresolved = p.normalize(p.join(current, remaining));
          if (unresolved == root || !p.isWithin(root, unresolved)) {
            return null;
          }
          return unresolved;
        }

        final String canonical;
        if (type == FileSystemEntityType.link) {
          canonical = Link(candidate).resolveSymbolicLinksSync();
        } else if (type == FileSystemEntityType.directory) {
          canonical = Directory(candidate).resolveSymbolicLinksSync();
        } else if (type == FileSystemEntityType.file) {
          if (index < parts.length - 1) return null;
          canonical = File(candidate).resolveSymbolicLinksSync();
        } else {
          return null;
        }

        current = p.normalize(canonical);
        if (current != root && !p.isWithin(root, current)) return null;

        // Komponen yang memiliki turunan harus benar-benar direktori.
        if (index < parts.length - 1 &&
            FileSystemEntity.typeSync(current, followLinks: false) !=
                FileSystemEntityType.directory) {
          return null;
        }
      }
      return current;
    } catch (_) {
      // Broken link, symlink loop, inaccessible/invalid path ditolak.
      return null;
    }
  }

  /// Snapshot SATU file sebelum mutasi. Return null bila path tak valid,
  /// tak terbaca, atau melebihi batas ukuran — snapshot bukan keharusan
  /// eksekusi tool (mutasi tetap berjalan tanpa undo).
  FileCheckpoint? snapshotFile(
    String workspaceRoot,
    String? relPath, {
    required String reason,
  }) {
    try {
      if (relPath == null) return null;
      final canonicalRoot = Directory(workspaceRoot).resolveSymbolicLinksSync();
      final resolved = _resolveInside(canonicalRoot, relPath);
      if (resolved == null) return null;
      final type = FileSystemEntity.typeSync(resolved, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        return FileCheckpoint(
          id: _nextId(),
          relPath: p.normalize(relPath),
          existed: false,
          content: null,
          at: DateTime.now().toUtc(),
          reason: reason,
        );
      }
      if (type == FileSystemEntityType.directory) {
        return _snapshotDirectory(canonicalRoot, resolved, relPath, reason);
      }
      if (type != FileSystemEntityType.file) return null;
      final file = File(resolved);
      final stat = file.statSync();
      if (stat.size > maxFileBytes) return null;
      final content = file.readAsStringSync();
      return FileCheckpoint(
        id: _nextId(),
        relPath: p.normalize(relPath),
        existed: true,
        content: content,
        at: DateTime.now().toUtc(),
        reason: reason,
      );
    } catch (_) {
      return null;
    }
  }

  FileCheckpoint? _snapshotDirectory(
    String workspaceRoot,
    String resolved,
    String relPath,
    String reason,
  ) {
    final canonicalRoot = Directory(workspaceRoot).resolveSymbolicLinksSync();
    final children = <FileCheckpoint>[];
    for (final entity in Directory(resolved).listSync(followLinks: false)) {
      if (children.length >= maxBatchFiles) return null;
      final childRelative = p.relative(entity.path, from: canonicalRoot);
      final type = FileSystemEntity.typeSync(entity.path, followLinks: false);
      final FileCheckpoint? child;
      if (type == FileSystemEntityType.directory) {
        child = _snapshotDirectory(
          canonicalRoot,
          entity.path,
          childRelative,
          reason,
        );
      } else if (type == FileSystemEntityType.file) {
        child = snapshotFile(canonicalRoot, childRelative, reason: reason);
      } else {
        return null;
      }
      if (child == null) return null;
      children.add(child);
    }
    return FileCheckpoint(
      id: _nextId(),
      relPath: p.normalize(relPath),
      existed: true,
      content: null,
      at: DateTime.now().toUtc(),
      reason: reason,
      isDirectory: true,
      children: children,
    );
  }

  /// Snapshot batch tool call mutatif (`{name: path}` dari args). Maks
  /// [maxBatchFiles] file per batch; sisanya diabaikan (fail-open).
  List<FileCheckpoint> snapshotBatch(
    String workspaceRoot,
    Iterable<(String name, String? path)> calls,
  ) {
    final out = <FileCheckpoint>[];
    for (final (name, path) in calls) {
      if (out.length >= maxBatchFiles) break;
      final cp = snapshotFile(workspaceRoot, path, reason: name);
      if (cp != null) out.add(cp);
    }
    return out;
  }

  /// Pulihkan satu batch checkpoint: tulis kembali isi lama, hapus file
  /// yang sebelumnya belum ada. Return (restored, failed) — path yang
  /// berhasil dan yang gagal dipulihkan (never-raises per file).
  (List<String>, List<String>) restore(
    String workspaceRoot,
    List<FileCheckpoint> checkpoints,
  ) {
    final restored = <String>[];
    final failed = <String>[];
    for (final cp in checkpoints) {
      try {
        final resolved = _resolveInside(workspaceRoot, cp.relPath);
        if (resolved != null && _restoreOne(workspaceRoot, cp, resolved)) {
          restored.add(cp.relPath);
        } else {
          failed.add(cp.relPath);
        }
      } catch (_) {
        failed.add(cp.relPath);
      }
    }
    return (restored, failed);
  }

  bool _restoreOne(
    String workspaceRoot,
    FileCheckpoint checkpoint,
    String resolved,
  ) {
    final type = FileSystemEntity.typeSync(resolved, followLinks: false);
    if (!checkpoint.existed) {
      if (type != FileSystemEntityType.notFound) {
        _deleteEntitySync(resolved, type);
      }
      return true;
    }
    if (checkpoint.isDirectory) {
      if (type != FileSystemEntityType.notFound) {
        _deleteEntitySync(resolved, type);
      }
      Directory(resolved).createSync(recursive: true);
      for (final child in checkpoint.children) {
        final childPath = _resolveInside(workspaceRoot, child.relPath);
        if (childPath == null ||
            !_restoreOne(workspaceRoot, child, childPath)) {
          return false;
        }
      }
      return true;
    }
    if (type == FileSystemEntityType.directory) {
      _deleteEntitySync(resolved, type);
    }
    final file = File(resolved);
    final parent = file.parent;
    if (!parent.existsSync()) parent.createSync(recursive: true);
    file.writeAsStringSync(checkpoint.content ?? '', flush: true);
    return true;
  }

  void _deleteEntitySync(String path, FileSystemEntityType type) {
    switch (type) {
      case FileSystemEntityType.directory:
        Directory(path).deleteSync(recursive: true);
      case FileSystemEntityType.file:
        File(path).deleteSync();
      case FileSystemEntityType.link:
        Link(path).deleteSync();
      default:
        throw FileSystemException('Jenis entity tidak didukung', path);
    }
  }
}
