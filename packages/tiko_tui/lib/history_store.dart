import 'dart:convert';
import 'dart:io';

/// Persists TUI/prompt history across sessions (most recent last).
class TuiHistoryStore {
  TuiHistoryStore(this.path);

  final String path;

  List<String> load({int limit = 500}) {
    final file = File(path);
    if (!file.existsSync()) return [];
    try {
      final lines = const LineSplitter()
          .convert(file.readAsStringSync())
          .where((l) => l.trim().isNotEmpty)
          .toList();
      return lines.length <= limit
          ? lines
          : lines.sublist(lines.length - limit);
    } on FileSystemException {
      return [];
    }
  }

  Future<void> save(List<String> lines, {int limit = 500}) async {
    final trimmed = lines.length <= limit
        ? lines
        : lines.sublist(lines.length - limit);
    final dir = File(path).parent;
    await dir.create(recursive: true);
    // Tulis atomik via nama tmp unik lalu rename: proses mati di tengah
    // tulisan tidak meninggalkan file riwayat terpotong/korup, dan dua save
    // bersamaan tidak berebut nama tmp yang sama.
    final tmp = File(
      '$path.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp',
    );
    await tmp.writeAsString('${trimmed.join('\n')}\n', flush: true);
    try {
      await tmp.rename(path);
    } on FileSystemException {
      // best-effort: kosongkan saja bila rename gagal (target terkunci).
      await tmp.delete();
      rethrow;
    }
  }
}

int _tmpSeq = 0;
