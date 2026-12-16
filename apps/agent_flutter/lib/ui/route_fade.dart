import 'package:flutter/material.dart';

import 'theme.dart';

/// UI-UX (docs/107): transisi antar halaman shell — fade + slide kecil
/// saat route berganti. Sebelumnya swap body terjadi seketika ("flash")
/// karena `PageTransitionsTheme` hanya berlaku untuk `Navigator.push`,
/// bukan pergantian child shell. Reduce motion → durasi nol (langsung
/// tampil), konsisten dengan token gerak [TikoMotion].
///
/// Catatan desain: [AnimatedSwitcher] tetap menampilkan halaman lama selama
/// transisi keluar (160 ms) — overlap sesaat yang wajar untuk pola fade;
/// konten interaktif halaman lama tidak menerima event baru karena sudah
/// digantikan sebagai child aktif.
class RouteFadeSwitcher extends StatelessWidget {
  const RouteFadeSwitcher({
    super.key,
    required this.routeKey,
    required this.child,
  });

  /// Kunci identitas halaman — pergantian nilai memicu transisi masuk.
  final Object routeKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = prefersReducedMotion(context);
    return AnimatedSwitcher(
      duration: reduceMotion ? Duration.zero : TikoMotion.durationSm,
      switchInCurve: TikoMotion.easeOut,
      switchOutCurve: TikoMotion.easeIn,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.02),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(key: ValueKey<Object>(routeKey), child: child),
    );
  }
}
