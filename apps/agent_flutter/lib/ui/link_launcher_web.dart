import 'dart:async';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

/// Web: buka URL di tab baru tanpa dependency tambahan (pola sama dengan
/// attachment_picker_web).
Future<void> openExternalLink(BuildContext context, Uri uri) async {
  web.window.open(uri.toString(), '_blank');
}
