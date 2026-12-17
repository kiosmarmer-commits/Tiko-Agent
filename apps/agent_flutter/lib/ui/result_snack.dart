import 'package:flutter/material.dart';

import 'theme.dart';

/// Notifikasi hasil aksi: SnackBar dengan aksi pemulihan opsional
/// (mis. "coba lagi") agar kegagalan tidak buntu — pengguna dapat
/// memulihkan langsung tanpa mencari ulang tombol sumber
/// (NN/g error-message guidelines, Material 3).
void showResultSnack(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        action: actionLabel == null || onAction == null
            ? null
            : SnackBarAction(label: actionLabel, onPressed: onAction),
      ),
    );
}

/// Notifikasi hasil aksi sukses/gagal berwarna (docs/117): menggantikan
/// duplikasi `SnackBar(backgroundColor: okColor/failColor)` di ~10 view —
/// menyatukan warna token, hideCurrentSnackBar (snackbar baru menggantikan
/// yang lama, tidak mengantri), dan pola aksi opsional.
void showStatusSnack(
  BuildContext context, {
  required bool ok,
  required String message,
  String? actionLabel,
  VoidCallback? onAction,
  Key? key,
  Duration? duration,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: key,
        duration: duration ?? const Duration(milliseconds: 4000),
        backgroundColor: ok ? context.simpulSuccess : context.simpulDanger,
        content: Text(message),
        action: actionLabel == null || onAction == null
            ? null
            : SnackBarAction(label: actionLabel, onPressed: onAction),
      ),
    );
}
