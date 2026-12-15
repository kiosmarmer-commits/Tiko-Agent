/// Pemutar audio hasil sintesis TTS daemon (docs/84) — conditional import:
/// web memutar mp3 via `package:web` (data URI, tanpa dependency baru);
/// platform lain mengembalikan false → engine jatuh kembali ke
/// `flutter_tts` lokal (fallback fail-soft, perilaku lama tetap).
library;

export 'voice_playback_stub.dart'
    if (dart.library.js_interop) 'voice_playback_web.dart';
