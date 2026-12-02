/// Pembuka URL eksternal untuk semua permukaan Tiko (C2 Chat-UX).
///
/// Implementasi dipilih via conditional import: web memakai `package:web`
/// (pola sama dengan attachment_picker_web — TANPA dependency baru), platform
/// IO memakai launcher OS (xdg-open/open/start) dengan fallback copy ke
/// clipboard bila launcher tidak tersedia.
library;

export 'link_launcher_io.dart'
    if (dart.library.js_interop) 'link_launcher_web.dart';

/// Pembersih URL sebelum dibuka: hanya http/https yang diizinkan (fail-closed
/// terhadap file:, javascript:, data:, dll. dari balasan agent).
Uri? safeExternalUri(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  return uri;
}
