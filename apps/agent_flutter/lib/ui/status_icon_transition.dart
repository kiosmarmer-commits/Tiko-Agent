import 'package:flutter/material.dart';

import 'theme.dart';

/// UI-UX (docs/109): transisi ikon status board (mission/swarm/teams) —
/// saat polling mengubah status kartu (queued → running → done), ikon dan
/// warna berganti dengan fade + scale mikro, bukan melompat. Ini satu-satunya
/// gerak di board: data tabel/daftar tetap tanpa animasi (tidak ada list
/// reordering animation yang mengaburkan perubahan data).
///
/// Reduce motion → ikon langsung berganti tanpa transisi.
class StatusIconTransition extends StatelessWidget {
  const StatusIconTransition({
    super.key,
    required this.statusKey,
    required this.icon,
    required this.color,
    this.size = 16,
  });

  /// Identitas status — pergantian nilai memicu transisi.
  final Object statusKey;
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (prefersReducedMotion(context)) {
      return Icon(icon, size: size, color: color);
    }
    return AnimatedSwitcher(
      duration: TikoMotion.durationSm,
      switchInCurve: TikoMotion.easeOut,
      switchOutCurve: TikoMotion.easeIn,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: animation, child: child),
      ),
      child: Icon(
        icon,
        key: ValueKey<Object>(statusKey),
        size: size,
        color: color,
      ),
    );
  }
}

/// Varian chip pill untuk label status yang warnanya berubah antar poll
/// (AnimatedContainer 150 ms — warna melunak, tidak melompat).
class StatusPillTransition extends StatelessWidget {
  const StatusPillTransition({
    super.key,
    required this.statusKey,
    required this.color,
    required this.label,
  });

  final Object statusKey;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration:
          prefersReducedMotion(context) ? Duration.zero : TikoMotion.durationSm,
      curve: TikoMotion.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          StatusIconTransition(statusKey: statusKey, icon: Icons.circle, color: color, size: 8),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
    );
  }
}
