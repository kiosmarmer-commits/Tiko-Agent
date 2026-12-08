import 'dart:convert';
import 'dart:io';

/// Menyimpan frame hasil CDP screencast sebagai artifact browser:
/// `<workspace>/.tiko/browser/recording-<ts>/frame-NNNN.png` + `manifest.json`
/// (url, durasi, jumlah frame, fps efektif, timestamp). Path relatif terhadap
/// workspace sehingga otomatis tampil di artifacts browser GUI.
///
/// Format frame: PNG ber-base64 dari `Page.startScreencast` (CDP). Tidak ada
/// muxing video (tanpa dependensi baru) — rekaman direpresentasikan sebagai
/// urutan frame + manifest yang bisa dirender ulang atau ditinjau per frame.
Map<String, dynamic> saveBrowserRecording({
  required String workspace,
  required List<String> framesBase64,
  required String url,
  required int durationMs,
  DateTime? now,
}) {
  if (workspace.trim().isEmpty) {
    throw ArgumentError('workspace wajib untuk menyimpan rekaman browser');
  }
  final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final dir = Directory('$workspace/.tiko/browser/recording-$timestamp');
  dir.createSync(recursive: true);
  var index = 0;
  for (final frame in framesBase64) {
    index++;
    final name = 'frame-${index.toString().padLeft(4, '0')}.png';
    File('${dir.path}/$name').writeAsBytesSync(base64.decode(frame));
  }
  final seconds = durationMs <= 0 ? 0 : durationMs / 1000;
  final manifest = {
    'url': url,
    'duration_ms': durationMs,
    'frames': framesBase64.length,
    'fps': seconds > 0 ? (framesBase64.length / seconds) : 0.0,
    'captured_at': (now ?? DateTime.now()).toUtc().toIso8601String(),
  };
  File(
    '${dir.path}/manifest.json',
  ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(manifest));
  return {
    'dir': '.tiko/browser/recording-$timestamp',
    'frames': framesBase64.length,
    'manifest': '.tiko/browser/recording-$timestamp/manifest.json',
    if (framesBase64.isNotEmpty)
      'first_frame': '.tiko/browser/recording-$timestamp/frame-0001.png',
  };
}
