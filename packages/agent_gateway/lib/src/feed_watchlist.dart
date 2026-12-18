// FeedWatchlistRegistry (GUI-P0 integrasi) — daftar feed RSS/Atom yang
// dipantau via tool `feed_check`. Persist di `$dataDir/feeds_watch.json`
// (fail-soft, id = md5 hex url); registry ini HANYA penyimpanan — fetch,
// parse, dan dedupe tetap di `FeedCheckTool` (agent_tools) via callback
// `feedCheckHandler` di HTTP API.

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;

/// Satu entri watchlist feed.
class FeedWatchEntry {
  const FeedWatchEntry({
    required this.id,
    required this.url,
    required this.addedAt,
  });

  /// Stabil dari url (md5 hex) — idempoten untuk add ganda.
  final String id;
  final String url;
  final String addedAt;

  Map<String, dynamic> toJson() => {'id': id, 'url': url, 'added_at': addedAt};

  static FeedWatchEntry fromJson(Map<String, dynamic> j) => FeedWatchEntry(
    id: j['id']?.toString() ?? '',
    url: j['url']?.toString() ?? '',
    addedAt: j['added_at']?.toString() ?? '',
  );
}

/// Registry watchlist feed (read + add + remove, persist JSON).
class FeedWatchlistRegistry {
  FeedWatchlistRegistry({required this.path, this.maxEntries = 100});

  /// Path file persist, mis. `$dataDir/feeds_watch.json`.
  final String path;

  /// Cap jumlah entri (FIFO saat penuh).
  final int maxEntries;

  /// Validasi URL feed: wajib http(s) + host; tanpa fetch.
  static bool validFeedUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return false;
    return const {'http', 'https'}.contains(uri.scheme.toLowerCase());
  }

  static String idFor(String url) =>
      crypto.md5.convert(utf8.encode(url)).toString().substring(0, 16);

  /// Muat watchlist (fail-soft): file hilang/korup → kosong.
  List<FeedWatchEntry> list() {
    final file = File(path);
    if (!file.existsSync()) return const [];
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      final raw = decoded is Map<String, dynamic> ? decoded['feeds'] : null;
      if (raw is! List) return const [];
      final out = <FeedWatchEntry>[];
      for (final e in raw) {
        if (e is! Map<String, dynamic>) continue;
        final entry = FeedWatchEntry.fromJson(e);
        if (entry.id.isEmpty || entry.url.isEmpty) continue;
        out.add(entry);
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Tambah url (idempoten berdasar id). Return entri; throw ArgumentError
  /// untuk url invalid atau watchlist penuh.
  FeedWatchEntry add(String url) {
    final clean = url.trim();
    if (!validFeedUrl(clean)) {
      throw ArgumentError('url feed wajib http(s) dengan host');
    }
    final entries = [...list()];
    final id = idFor(clean);
    final existing = entries.where((e) => e.id == id).toList();
    if (existing.isNotEmpty) return existing.first;
    if (entries.length >= maxEntries) {
      throw StateError('watchlist feed penuh (maks $maxEntries)');
    }
    final entry = FeedWatchEntry(
      id: id,
      url: clean,
      addedAt: DateTime.now().toUtc().toIso8601String(),
    );
    entries.add(entry);
    _persist(entries);
    return entry;
  }

  /// Hapus berdasar id; return true bila ada yang dihapus.
  bool remove(String id) {
    final entries = [...list()];
    final kept = entries.where((e) => e.id != id).toList();
    if (kept.length == entries.length) return false;
    _persist(kept);
    return true;
  }

  void _persist(List<FeedWatchEntry> entries) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    // Tulis atomik via tmp + rename (pola store lain di repo): crash di
    // tengah penulisan tidak boleh merusak watchlist yang sudah ada.
    final tmp = File(
      '$path.${DateTime.now().microsecondsSinceEpoch}.${_persistSeq++}.tmp',
    );
    tmp.writeAsStringSync(
      jsonEncode({
        'version': 1,
        'feeds': [for (final e in entries) e.toJson()],
      }),
      flush: true,
    );
    tmp.renameSync(path);
  }

  static int _persistSeq = 0;
}

/// Nama file watchlist default di bawah [dataDir].
String defaultFeedWatchlistPath(String dataDir) =>
    p.join(dataDir, 'feeds_watch.json');
