import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:agent_core/agent_core.dart';

int _tmpSeq = 0;

/// Memex8 memory plugin (plugin Hermes-parity): working memory 8 slot
/// (evict LRU) + arsip episodic penuh.
///
/// Model mentalnya mirip "memex": hanya [slotCount] rekaman terpanas yang
/// dipertahankan di working memory; rekaman yang ter-evict tidak hilang
/// melainkan pindah ke arsip episodic dan tetap bisa dicari. Skor search
/// gabungan: kecocokan substring + decay recency eksponensial.
///
/// Lokal dan offline-first: state disimpan JSON di [path] secara atomik
/// (tulis `.tmp` lalu rename).
class Memex8MemoryProvider implements MemoryProvider {
  Memex8MemoryProvider({
    required this.path,
    this.slotCount = 8,
    this.halfLife = const Duration(hours: 24),
    DateTime Function()? now,
  }) : _now = now ?? (() => DateTime.now().toUtc()) {
    _load();
  }

  final String path;
  final int slotCount;
  final Duration halfLife;
  final DateTime Function() _now;

  /// Slot working memory: id -> rekaman (maks [slotCount], evict LRU).
  final Map<String, _MemexEntry> _slots = {};

  /// Urutan akses LRU (paling belakang = paling baru disentuh).
  final List<String> _lru = [];

  /// Arsip episodic: semua rekaman yang pernah di-upsert.
  final Map<String, _MemexEntry> _archive = {};

  @override
  String get name => 'memex8';

  /// Id rekaman yang saat ini menempati slot working memory (urutan LRU:
  /// paling awal = kandidat evict berikutnya).
  List<String> get slotIds => List<String>.unmodifiable(_lru);

  /// Jumlah rekaman di arsip episodic.
  int get archiveLength => _archive.length;

  void _touch(String id) {
    _lru.remove(id);
    _lru.add(id);
  }

  @override
  Future<void> upsert(MemoryRecord record) async {
    final entry = _MemexEntry(
      id: record.id,
      text: record.text,
      ownerKey: record.ownerKey,
      tags: record.tags,
      createdAt: record.createdAt ?? _now(),
      lastAccess: _now(),
    );
    _slots[record.id] = entry;
    _archive[record.id] = entry;
    _touch(record.id);
    while (_slots.length > slotCount) {
      final evict = _lru.firstWhere(
        _slots.containsKey,
        orElse: () => _slots.keys.first,
      );
      _lru.remove(evict);
      _slots.remove(evict);
    }
    await _save();
  }

  /// Rekam arsip selalu ikut; slot hot dinilai dari recency.
  double _scoreEntry(_MemexEntry e, String query) {
    final q = query.toLowerCase();
    final text = e.text.toLowerCase();
    var score = 0.0;
    if (text == q) {
      score = 1.0;
    } else if (text.contains(q)) {
      score = 0.8;
    } else {
      final tokens = q.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
        ..removeWhere((t) => t.isEmpty);
      if (tokens.isEmpty) return 0.0;
      var hits = 0;
      for (final t in tokens) {
        if (text.contains(t)) hits++;
      }
      score = 0.6 * hits / tokens.length;
    }
    if (score <= 0) return 0.0;
    final age = _now().difference(e.createdAt);
    final decay = _halfLifeScale(age);
    return score * decay;
  }

  double _halfLifeScale(Duration age) {
    final halfLives = age.inMilliseconds / halfLife.inMilliseconds;
    if (halfLives <= 0) return 1.0;
    // 2^(-halfLives) via exp stabil secara numerik. Deret Taylor terpotong
    // (implementasi lama) divergen untuk usia besar: mulai ~10.54 half-life
    // jumlah parsialnya berubah tanda menjadi NEGATIF sehingga skor decay
    // <= 0 dan rekaman lama hilang dari hasil search (regresi
    // docs/57, terdeteksi CI 2026-12-11).
    return math.exp(-halfLives * math.ln2);
  }

  @override
  Future<List<MemoryRecord>> search(
    String query, {
    int k = 8,
    String? ownerKey,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final candidates = <String, (double, _MemexEntry)>{};
    for (final e in _archive.values) {
      if (ownerKey != null && e.ownerKey != ownerKey) continue;
      candidates[e.id] = (_scoreEntry(e, q), e);
    }
    // Slot hot mendapat bonus recency eksplisit (lastAccess).
    for (final id in _slots.keys) {
      final e = _archive[id];
      if (e == null) continue;
      if (ownerKey != null && e.ownerKey != ownerKey) continue;
      final base = _scoreEntry(e, q);
      if (base <= 0) continue;
      final hotBonus = 0.1;
      candidates[id] = (base + hotBonus, e);
    }
    final ranked = candidates.entries.where((e) => e.value.$1 > 0).toList()
      ..sort((a, b) => b.value.$1.compareTo(a.value.$1));
    return ranked.take(k).map((e) {
      final entry = e.value.$2;
      _touch(entry.id);
      return MemoryRecord(
        id: entry.id,
        text: entry.text,
        score: e.value.$1.clamp(0.0, 1.0),
        ownerKey: entry.ownerKey,
        tags: entry.tags,
        createdAt: entry.createdAt,
      );
    }).toList();
  }

  @override
  Future<void> forget(String id) async {
    _slots.remove(id);
    _lru.remove(id);
    _archive.remove(id);
    await _save();
  }

  void _load() {
    final f = File(path);
    if (!f.existsSync()) return;
    try {
      final json = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      final slots = json['slots'] as Map<String, dynamic>? ?? {};
      slots.forEach((id, raw) {
        final e = _decodeEntry(id, raw as Map<String, dynamic>);
        if (e != null) _slots[id] = e;
      });
      final archived = json['archive'] as Map<String, dynamic>? ?? {};
      archived.forEach((id, raw) {
        final e = _decodeEntry(id, raw as Map<String, dynamic>);
        if (e != null) _archive[id] = e;
      });
      _lru
        ..clear()
        ..addAll((json['lru'] as List<dynamic>? ?? []).map((e) => '$e'));
    } catch (_) {
      // State korup dimulai kosong; rekaman tetap bisa di-upsert ulang.
      // best-effort
    }
  }

  _MemexEntry? _decodeEntry(String id, Map<String, dynamic> m) {
    final text = m['text'] as String?;
    if (text == null || text.isEmpty) return null;
    return _MemexEntry(
      id: id,
      text: text,
      ownerKey: m['owner_key'] as String?,
      tags:
          (m['tags'] as List<dynamic>?)?.map((e) => '$e').toList() ?? const [],
      createdAt: DateTime.tryParse(m['created_at'] as String? ?? '') ?? _now(),
      lastAccess:
          DateTime.tryParse(m['last_access'] as String? ?? '') ?? _now(),
    );
  }

  Future<void> _save() async {
    await File(path).parent.create(recursive: true);
    final tmp = File(
      '$path.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp',
    );
    await tmp.writeAsString(
      jsonEncode({
        'slots': {for (final e in _slots.entries) e.key: _encodeEntry(e.value)},
        'archive': {
          for (final e in _archive.entries) e.key: _encodeEntry(e.value),
        },
        'lru': _lru,
      }),
    );
    await tmp.rename(path);
  }

  Map<String, dynamic> _encodeEntry(_MemexEntry e) => {
    'text': e.text,
    'owner_key': e.ownerKey,
    'tags': e.tags,
    'created_at': e.createdAt.toIso8601String(),
    'last_access': e.lastAccess.toIso8601String(),
  };
}

class _MemexEntry {
  _MemexEntry({
    required this.id,
    required this.text,
    this.ownerKey,
    this.tags = const [],
    required this.createdAt,
    required this.lastAccess,
  });

  final String id;
  final String text;
  final String? ownerKey;
  final List<String> tags;
  final DateTime createdAt;
  final DateTime lastAccess;
}
