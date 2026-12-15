/// Asset host internal (docs/80): media yang disimpan lokal lalu disajikan
/// dengan URL publik deterministik untuk adapter sosial yang mewajibkan URL
/// (Pinterest/Instagram/YouTube/TikTok — docs/69 §2).
///
/// Prinsip fail-closed & additive:
/// - Aktif hanya bila config `agent.assets: true`; runtime tanpa knob ini
///   tidak membuat store.
/// - Identitas aset = sha256 konten (hex 64). File sama → id sama → dedup
///   otomatis, dan id tidak bisa ditebak tanpa kontennya.
/// - Mime di-allowlist ketat (image/video/audio + pdf); ukuran dibatasi
///   `agent.assets_max_bytes` (default 25 MiB).
/// - Tidak ada fetch jaringan, tidak ada hapus via API, tidak ada eksekusi —
///   read-only serving byte yang pernah di-upload operator/agent.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Ekstensi file yang diizinkan per mime; mime di luar peta ini ditolak.
const Map<String, String> kAssetMimeExt = {
  'image/png': 'png',
  'image/jpeg': 'jpg',
  'image/gif': 'gif',
  'image/webp': 'webp',
  'video/mp4': 'mp4',
  'video/webm': 'webm',
  'video/quicktime': 'mov',
  'audio/mpeg': 'mp3',
  'audio/wav': 'wav',
  'audio/mp4': 'm4a',
  'application/pdf': 'pdf',
};

/// Pola id aset yang aman (sha256 hex 64) — menolak traversal path.
final RegExp _assetIdPattern = RegExp(r'^[a-f0-9]{64}$');

class AssetStore {
  AssetStore({
    required this.root,
    required this.maxBytes,
    required this.publicBaseUrl,
  });

  /// Direktori penyimpanan (`<dataDir>/assets`).
  final String root;

  /// Batas ukuran per aset dalam byte.
  final int maxBytes;

  /// Base URL publik (mis. `https://tiko.example.com`); tanpa trailing slash.
  final String publicBaseUrl;

  bool _ensured = false;

  void _ensureRoot() {
    if (_ensured) return;
    Directory(root).createSync(recursive: true);
    _ensured = true;
  }

  /// Simpan byte sebagai aset publik. Return map: id, url, mime, bytes,
  /// sha256. Dedup: konten sama → file sama (id deterministik).
  ///
  /// Throw [ArgumentError] untuk input tidak valid (mime/ukuran/base URL
  /// kosong) — dipetakan 400 di gateway; [StateError] bila base URL belum
  /// disetel.
  Future<Map<String, dynamic>> save(
    List<int> bytes,
    String mime, {
    String? filename,
  }) async {
    final normalizedMime = mime.toLowerCase().trim();
    final ext = kAssetMimeExt[normalizedMime];
    if (ext == null) {
      throw ArgumentError.value(
        mime,
        'mime',
        'tipe aset tidak didukung. Yang didukung: '
        '${kAssetMimeExt.keys.join(', ')}',
      );
    }
    if (bytes.isEmpty) {
      throw ArgumentError('aset kosong');
    }
    if (bytes.length > maxBytes) {
      throw ArgumentError(
        'aset terlalu besar (${bytes.length} byte); '
        'maksimum $maxBytes byte',
      );
    }
    if (publicBaseUrl.isEmpty) {
      throw StateError(
        'agent.assets_public_base_url belum diatur — URL publik '
        'tidak bisa dibentuk',
      );
    }
    final digest = sha256.convert(bytes).toString();
    _ensureRoot();
    final file = File('$root/$digest.$ext');
    if (!file.existsSync()) {
      await file.writeAsBytes(Uint8List.fromList(bytes), flush: true);
    }
    return {
      'id': digest,
      'url': '$publicBaseUrl/v1/assets/$digest',
      'mime': normalizedMime,
      'bytes': bytes.length,
      'sha256': digest,
      if (filename != null && filename.trim().isNotEmpty)
        'filename': filename.trim(),
    };
  }

  /// Baca aset by id (sha256 hex 64). Return null bila tidak dikenal.
  /// Fail-closed: id di luar pola → null (tidak pernah menyentuh disk).
  Map<String, dynamic>? read(String id) {
    final normalized = id.toLowerCase().trim();
    if (!_assetIdPattern.hasMatch(normalized)) return null;
    final dir = Directory(root);
    if (!dir.existsSync()) return null;
    for (final entity in dir.listSync()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (!name.startsWith('$normalized.')) continue;
      final ext = name.substring(normalized.length + 1);
      String? mime;
      for (final entry in kAssetMimeExt.entries) {
        if (entry.value == ext) {
          mime = entry.key;
          break;
        }
      }
      if (mime == null) continue;
      final bytes = entity.readAsBytesSync();
      // Integritas: nama file = sha256 konten; mismatch (mis. file rusak /
      // diubah manual) → dianggap tidak ada, jangan sajikan byte asing.
      if (sha256.convert(bytes).toString() != normalized) return null;
      return {
        'id': normalized,
        'mime': mime,
        'bytes': bytes,
      };
    }
    return null;
  }
}
