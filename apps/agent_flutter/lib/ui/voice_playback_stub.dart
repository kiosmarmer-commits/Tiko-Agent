/// Stub playback untuk platform non-web: belum ada dukungan pemutar audio
/// (desktop/mobile memakai `flutter_tts` platform lokal — fallback docs/84).
/// Return false → pemanggil jatuh ke `flutter_tts`.
library;

/// Mencoba memutar [bytes] (mp3). Selalu false di stub ini.
Future<bool> playAudioBytes(List<int> bytes, void Function() onDone) async =>
    false;

/// Apakah platform ini mendukung pemutaran audio daemon.
bool get playbackSupported => false;
