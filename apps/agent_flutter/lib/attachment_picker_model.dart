/// Model hasil pemilihan lampiran (C2 Chat-UX). Dipisah agar stub, web,
/// desktop, dan pemanggil memakai satu tipe yang sama tanpa dependensi
/// platform.
library;

import 'dart:convert';

/// Batas partisipan (C2 Chat-UX) — harus sinkron dengan allowlist daemon
/// (`HttpApiServer._parseAttachments`): maksimum 4 file, 2 MiB per file.
const int attachmentMaxFiles = 4;
const int attachmentMaxBytes = 2 * 1024 * 1024;

/// Peta ekstensi → mime untuk file tanpa mime dari platform (desktop).
const Map<String, String> kAttachmentExtMime = {
  'md': 'text/plain',
  'txt': 'text/plain',
  'log': 'text/plain',
  'csv': 'text/plain',
  'json': 'application/json',
  'jsonl': 'application/x-ndjson',
  'ndjson': 'application/x-ndjson',
  'yaml': 'application/yaml',
  'yml': 'application/yaml',
  'toml': 'application/toml',
  'xml': 'application/xml',
  'js': 'application/javascript',
  'sh': 'application/x-sh',
  'dart': 'text/plain',
  'py': 'text/plain',
  'go': 'text/plain',
  'rs': 'text/plain',
  'java': 'text/plain',
  'kt': 'text/plain',
  'ts': 'text/plain',
  'tsx': 'text/plain',
  'jsx': 'text/plain',
  'c': 'text/plain',
  'h': 'text/plain',
  'cpp': 'text/plain',
  'ini': 'text/plain',
  'env': 'text/plain',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'gif': 'image/gif',
  'webp': 'image/webp',
};

/// Allowlist mime — sama dengan daemon (`_attachmentMimeAllowed`).
bool attachmentMimeAllowed(String mime) {
  if (mime.startsWith('image/')) {
    return const {'image/png', 'image/jpeg', 'image/gif', 'image/webp'}
        .contains(mime);
  }
  if (mime.startsWith('text/')) return true;
  return const {
    'application/json',
    'application/x-ndjson',
    'application/yaml',
    'application/x-yaml',
    'application/toml',
    'application/xml',
    'application/javascript',
    'application/x-sh',
  }.contains(mime);
}

/// Mime dari nama file (desktop / fallback platform yang tidak memberi
/// tipe). Kosong bila ekstensi tidak dikenal → ditolak allowlist.
String attachmentMimeForName(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return '';
  return kAttachmentExtMime[name.substring(dot + 1).toLowerCase()] ?? '';
}

class PickedAttachment {
  PickedAttachment({
    required this.name,
    required this.mime,
    required this.dataBase64,
  });

  /// Konstruk tervalidasi (desktop): mime dari platform atau dari nama,
  /// ukuran dibatasi, fail-jujur dengan pesan Indonesia yang sama semantik
  /// dengan pemilih web.
  factory PickedAttachment.fromBytes(
    String name,
    List<int> bytes, {
    String? mimeHint,
  }) {
    final mime = (mimeHint != null && mimeHint.isNotEmpty)
        ? mimeHint.toLowerCase()
        : attachmentMimeForName(name);
    if (!attachmentMimeAllowed(mime)) {
      throw AttachmentPickerException(
        '"$name": tipe file tidak didukung. Yang didukung: teks/*.txt/'
        'md/json/yaml/toml/code, image png/jpeg/gif/webp.',
      );
    }
    if (bytes.length > attachmentMaxBytes) {
      throw AttachmentPickerException(
        '"$name" terlalu besar (${bytes.length} byte); '
        'maksimum $attachmentMaxBytes byte (2 MiB).',
      );
    }
    return PickedAttachment(
      name: name,
      mime: mime,
      dataBase64: base64Encode(bytes),
    );
  }

  final String name;
  final String mime;
  final String dataBase64;
}

/// Ditampilkan apa adanya lewat SnackBar — pesan bahasa Indonesia yang
/// menyebut batas (jumlah/ukuran/mime).
class AttachmentPickerException implements Exception {
  AttachmentPickerException(this.message);
  final String message;

  @override
  String toString() => message;
}
