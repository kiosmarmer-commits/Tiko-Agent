import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/loc.dart';

/// IO (Android/desktop): buka URL via launcher platform; bila gagal atau
/// launcher tidak ada, URL disalin ke clipboard dengan feedback SnackBar.
Future<void> openExternalLink(BuildContext context, Uri uri) async {
  final command = switch (Platform.operatingSystem) {
    'macos' => 'open',
    'windows' => 'start',
    _ => 'xdg-open',
  };
  try {
    final process = await Process.start(command, [uri.toString()]);
    final code = await process.exitCode.timeout(const Duration(seconds: 5));
    if (code == 0) return;
  } catch (_) {
    // Launcher tidak tersedia / gagal — jatuh ke fallback clipboard.
  }
  await Clipboard.setData(ClipboardData(text: uri.toString()));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(locOf(context).urlCopied('$uri')),
      duration: const Duration(seconds: 2),
    ),
  );
}
