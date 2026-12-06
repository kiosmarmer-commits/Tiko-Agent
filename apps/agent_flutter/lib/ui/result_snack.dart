import 'package:flutter/material.dart';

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
