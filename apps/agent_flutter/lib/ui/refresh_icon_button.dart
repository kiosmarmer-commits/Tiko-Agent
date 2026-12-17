import 'package:flutter/material.dart';

import 'theme.dart';

/// UI-UX (docs/111): tombol refresh yang memperlihatkan keadaan memuat —
/// ikon berganti spinner kecil selama fetch berjalan. Sebelumnya ikon
/// refresh statis di semua halaman sehingga pengguna tidak tahu refresh
/// sedang terjadi. Reduce motion → crossfade dilepas (langsung ganti),
/// spinner tetap tampil karena menandakan proses nyata, bukan dekorasi.
class RefreshIconButton extends StatelessWidget {
  const RefreshIconButton({
    super.key,
    required this.onPressed,
    required this.refreshing,
    this.tooltip,
    this.iconSize = 24,
  });

  final VoidCallback? onPressed;

  /// True saat fetch berjalan — spinner kecil menggantikan ikon.
  final bool refreshing;

  final String? tooltip;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = prefersReducedMotion(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: AnimatedSwitcher(
        duration: reduceMotion ? Duration.zero : TikoMotion.durationSm,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: animation, child: child),
        ),
        child: refreshing
            ? SizedBox(
                key: const ValueKey('refresh-spin'),
                width: iconSize * 0.75,
                height: iconSize * 0.75,
                child: const CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(
                Icons.refresh_outlined,
                key: const ValueKey('refresh-icon'),
                size: iconSize,
              ),
      ),
    );
  }
}
