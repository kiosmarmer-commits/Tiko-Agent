import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:agent_core/agent_core.dart';

int _tmpSeq = 0;

/// Holographic associative memory (plugin Hermes-parity).
///
/// Implementasi asosiasi holografik gaya HRR (Holographic Reduced
/// Representation, Plate): vektor acak deterministik per token (seeded dari
/// hash token), rekaman disimpan sebagai SUPERPOSISI ternormalisasi dari
/// vektor tokennya. Pencarian memakai dot product vektor kueri (dibangun
/// dengan cara yang sama) — rekaman yang berbagi token paling banyak
/// mendapat skor tertinggi tanpa perlu embedder eksternal.
///
/// Lokal dan offline-first: state disimpan JSON di [path]; vektor tidak
/// pernah disimpan karena direproduksi deterministik dari teks.
class HolographicMemoryProvider implements MemoryProvider {
  HolographicMemoryProvider({required this.path, this.dimensions = 512}) {
    _load();
  }

  final String path;
  final int dimensions;

  final Map<String, _HoloRecord> _records = {};

  @override
  String get name => 'holographic';

  static List<String> _tokenize(String text) => text
      .toLowerCase()
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((t) => t.isNotEmpty)
      .toList();

  /// Vektor acak deterministik untuk satu token: LCG seeded dari FNV-1a —
  /// hash stabil antar proses (String.hashCode Dart berubah tiap run,
  /// sehingga vektor tidak dapat direproduksi setelah restart).
  List<double> _tokenVector(String token) {
    var seed = _hashStabil(token);
    final vec = List<double>.filled(dimensions, 0.0);
    for (var i = 0; i < dimensions; i++) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      // bipolar ±1/√d agar superposisi mempertahankan skala kosinus.
      vec[i] = ((seed >> 16) & 1) == 1 ? 1.0 : -1.0;
    }
    final norm = math.sqrt(dimensions);
    return [for (final v in vec) v / norm];
  }

  /// FNV-1a 32-bit atas kode UTF-16, disamarkan ke 31 bit positif.
  static int _hashStabil(String token) {
    var h = 0x811c9dc5;
    for (var i = 0; i < token.length; i++) {
      h ^= token.codeUnitAt(i);
      h = (h * 0x01000193) & 0x7fffffff;
    }
    return h;
  }

  List<double> _encode(String text) {
    final vec = List<double>.filled(dimensions, 0.0);
    final tokens = _tokenize(text);
    if (tokens.isEmpty) return vec;
    for (final t in tokens) {
      final tv = _tokenVector(t);
      for (var i = 0; i < dimensions; i++) {
        vec[i] += tv[i];
      }
    }
    return _normalize(vec);
  }

  static double _dot(List<double> a, List<double> b) {
    var sum = 0.0;
    final n = a.length < b.length ? a.length : b.length;
    for (var i = 0; i < n; i++) {
      sum += a[i] * b[i];
    }
    return sum;
  }

  static List<double> _normalize(List<double> v) {
    final norm = math.sqrt(_dot(v, v));
    if (norm <= 0) return v;
    return [for (final x in v) x / norm];
  }

  @override
  Future<void> upsert(MemoryRecord record) async {
    _records[record.id] = _HoloRecord(
      id: record.id,
      text: record.text,
      ownerKey: record.ownerKey,
      tags: record.tags,
      createdAt: record.createdAt ?? DateTime.now().toUtc(),
    );
    await _save();
  }

  @override
  Future<List<MemoryRecord>> search(
    String query, {
    int k = 8,
    String? ownerKey,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final queryVec = _encode(q);
    final candidates =
        _records.values
            .where((r) => ownerKey == null || r.ownerKey == ownerKey)
            .map((r) => (record: r, score: _dot(queryVec, _encode(r.text))))
            .where((e) => e.score > 0.05)
            .toList()
          ..sort((a, b) => b.score.compareTo(a.score));
    return candidates
        .take(k)
        .map(
          (e) => MemoryRecord(
            id: e.record.id,
            text: e.record.text,
            score: e.score.clamp(0.0, 1.0),
            ownerKey: e.record.ownerKey,
            tags: e.record.tags,
            createdAt: e.record.createdAt,
          ),
        )
        .toList();
  }

  @override
  Future<void> forget(String id) async {
    _records.remove(id);
    await _save();
  }

  void _load() {
    final f = File(path);
    if (!f.existsSync()) return;
    try {
      final json = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      final items = json['records'] as Map<String, dynamic>? ?? {};
      items.forEach((id, raw) {
        final m = raw as Map<String, dynamic>;
        _records[id] = _HoloRecord(
          id: id,
          text: m['text'] as String? ?? '',
          ownerKey: m['owner_key'] as String?,
          tags:
              (m['tags'] as List<dynamic>?)?.map((e) => '$e').toList() ??
              const [],
          createdAt: DateTime.tryParse(
            m['created_at'] as String? ?? '',
          )?.toUtc(),
        );
      });
    } catch (_) {
      // Index korup dimulai kosong — vektor direproduksi dari teks sehingga
      // tidak ada kehilangan representasi. // best-effort
    }
  }

  Future<void> _save() async {
    await File(path).parent.create(recursive: true);
    final tmp = File(
      '$path.${DateTime.now().microsecondsSinceEpoch}.${_tmpSeq++}.tmp',
    );
    await tmp.writeAsString(
      jsonEncode({
        'records': {
          for (final e in _records.entries)
            e.key: {
              'text': e.value.text,
              'owner_key': e.value.ownerKey,
              'tags': e.value.tags,
              'created_at': e.value.createdAt?.toIso8601String(),
            },
        },
      }),
    );
    await tmp.rename(path);
  }
}

class _HoloRecord {
  _HoloRecord({
    required this.id,
    required this.text,
    this.ownerKey,
    this.tags = const [],
    this.createdAt,
  });

  final String id;
  final String text;
  final String? ownerKey;
  final List<String> tags;
  final DateTime? createdAt;
}
