import 'package:flutter/material.dart';

import 'activity_motion.dart';

/// Teks dengan sapuan shimmer (AV-011, tabel T-3).
///
/// Gradien horizontal tiga titik (warna dasar, sorot, warna dasar) selebar dua
/// kali teks bergeser dari kiri ke kanan secara linear, satu siklus per
/// [ActivityMotion.shimmer]. Pada reduce-motion ([active] salah) teks tampil
/// statis dengan warna dasar (muted).
///
/// Dipasang pada teks label strip yang sudah ada, bukan pada teks baru.
class ShimmerText extends StatefulWidget {
  const ShimmerText(
    this.text, {
    super.key,
    this.style,
    this.baseColor,
    this.highlightColor,
    this.active,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle? style;

  /// Null = `colorScheme.onSurfaceVariant`. Strip sebaiknya memberi warna muted.
  final Color? baseColor;

  /// Null = `colorScheme.onSurface`.
  final Color? highlightColor;

  /// Null = ikuti `MediaQuery.disableAnimationsOf`.
  final bool? active;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  State<ShimmerText> createState() => _ShimmerTextState();
}

class _ShimmerTextState extends State<ShimmerText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: ActivityMotion.shimmer,
  );
  bool _active = true;

  void _sync() {
    if (_active) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active = widget.active ?? !MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(ShimmerText oldWidget) {
    super.didUpdateWidget(oldWidget);
    _active = widget.active ?? !MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = widget.baseColor ?? scheme.onSurfaceVariant;
    final highlight = widget.highlightColor ?? scheme.onSurface;
    final baseStyle = widget.style ?? DefaultTextStyle.of(context).style;

    if (!_active) {
      return KeyedSubtree(
        key: const ValueKey('av-shimmer'),
        child: Text(
          widget.text,
          style: baseStyle.copyWith(color: base),
          maxLines: widget.maxLines,
          overflow: widget.overflow,
        ),
      );
    }

    final text = Text(
      widget.text,
      style: baseStyle.copyWith(color: Colors.white),
      maxLines: widget.maxLines,
      overflow: widget.overflow,
    );
    return KeyedSubtree(
      key: const ValueKey('av-shimmer'),
      child: AnimatedBuilder(
        animation: _controller,
        child: text,
        builder: (context, child) => ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) {
            final w = bounds.width;
            if (w <= 0) {
              return LinearGradient(colors: [base, base]).createShader(bounds);
            }
            final dx = -2 * w + 4 * w * _controller.value;
            return LinearGradient(
              colors: [base, highlight, base],
              stops: const [0.0, 0.5, 1.0],
            ).createShader(Rect.fromLTWH(dx, 0, 2 * w, bounds.height));
          },
          child: child,
        ),
      ),
    );
  }
}
