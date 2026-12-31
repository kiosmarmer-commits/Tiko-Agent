import 'dart:convert';

import 'interfaces.dart';
import 'models.dart';

/// GAP-4 (docs/42): cache hasil tool read-only (dedup exact-match).
///
/// Tool call identik dalam satu turn/antar turn dekat sering diulang model
/// (read/grep/web_fetch). Cache ini hanya menyimpan hasil NON-error dari
/// call yang dinyatakan cacheable oleh pemanggil (allowlist, default OFF),
/// dengan TTL dan LRU sederhana. Fail-closed by design: tanpa allowlist
/// tidak ada hasil yang pernah disajikan dari cache.
class ToolResultCache {
  ToolResultCache({
    this.maxEntries = 64,
    this.ttl = const Duration(minutes: 10),
  }) {
    if (maxEntries < 1) throw ArgumentError('maxEntries harus >= 1');
  }

  final int maxEntries;
  final Duration ttl;
  final Map<String, _CacheEntry> _store = {};
  int hits = 0;
  int misses = 0;

  /// Kunci stabil: nama tool + hash FNV-1a dari argumen kanonik (kunci
  /// JSON diurutkan) sehingga urutan key map tidak mempengaruhi hit.
  static String stableKey(String name, Map<String, dynamic> args) {
    return name + '|' + _fnv1a(_canonicalJson(args)).toRadixString(16);
  }

  static String _canonicalJson(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((k) => k.toString()).toList()..sort();
      final parts = <String>[];
      for (final k in keys) {
        parts.add(jsonEncode(k) + ':' + _canonicalJson(value[k]));
      }
      return '{' + parts.join(',') + '}';
    }
    if (value is List) {
      return '[' + value.map(_canonicalJson).join(',') + ']';
    }
    return jsonEncode(value);
  }

  static int _fnv1a(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h;
  }

  ToolResult? get(ToolCall call) {
    final key = stableKey(call.name, call.args);
    final e = _store[key];
    if (e == null) {
      misses++;
      return null;
    }
    if (DateTime.now().toUtc().isAfter(e.expiresAt)) {
      _store.remove(key);
      misses++;
      return null;
    }
    hits++;
    return ToolResult(
      callId: call.id,
      content: e.content,
      discoveredTools: e.discoveredTools,
    );
  }

  void put(ToolCall call, ToolResult result) {
    if (result.isError) return; // error tidak pernah di-cache
    final key = stableKey(call.name, call.args);
    if (_store.length >= maxEntries && !_store.containsKey(key)) {
      _store.remove(_store.keys.first);
    }
    _store[key] = _CacheEntry(
      content: result.content,
      expiresAt: DateTime.now().toUtc().add(ttl),
      discoveredTools: result.discoveredTools,
    );
  }

  Map<String, dynamic> stats() => {
        'entries': _store.length,
        'hits': hits,
        'misses': misses,
      };

  void clear() {
    _store.clear();
    hits = 0;
    misses = 0;
  }
}

class _CacheEntry {
  const _CacheEntry({
    required this.content,
    required this.expiresAt,
    this.discoveredTools = const [],
  });
  final String content;
  final DateTime expiresAt;
  final List<ToolSpec> discoveredTools;
}

/// Wrapper [ToolExecutor] yang menyajikan hasil cache untuk call yang
/// dinyatakan aman oleh [isCacheable]. Hasil error selalu dieksekusi ulang.
class CachedToolExecutor implements ToolExecutor {
  CachedToolExecutor(this.inner, {required this.cache, this.isCacheable});

  final ToolExecutor inner;
  final ToolResultCache cache;
  final bool Function(ToolCall call)? isCacheable;

  @override
  Future<ToolResult> run(ToolCall call, ToolContext ctx) async {
    final cacheable = isCacheable?.call(call) ?? false;
    if (cacheable) {
      final cached = cache.get(call);
      if (cached != null) return cached;
    }
    final result = await inner.run(call, ctx);
    if (cacheable) cache.put(call, result);
    return result;
  }
}
