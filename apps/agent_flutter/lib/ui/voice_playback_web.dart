/// Web: putar mp3 dari daemon TTS via `HTMLAudioElement` dengan data URI
/// (tanpa dependency baru — docs/84). `onDone` dipanggil saat playback
/// selesai. Return false bila browser menolak play (auto-play policy).
library;

import 'dart:convert';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

/// Apakah platform ini mendukung pemutaran audio daemon.
bool get playbackSupported => true;

/// Memutar [bytes] (mp3) di elemen audio browser.
Future<bool> playAudioBytes(List<int> bytes, void Function() onDone) async {
  final audio = web.HTMLAudioElement();
  var done = false;
  void finish() {
    if (done) return;
    done = true;
    onDone();
  }

  audio.onended = ((web.Event _) => finish()).toJS;
  audio.onerror = ((web.Event _) => finish()).toJS;
  audio.src =
      'data:audio/mpeg;base64,${base64Encode(bytes)}';
  try {
    await audio.play().toDart;
  } catch (_) {
    return false;
  }
  return true;
}
